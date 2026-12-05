//! Fast wake word, ahead of Whisper: openWakeWord v0.5.1's ONNX chain (mel spectrogram → speech
//! embedding → classifier) on the raw mic stream. It scores every 80 ms, so the ack can play on the
//! phrase itself instead of after the VAD tail and a wake-check transcription.
//!
//! The models live in `$WAKE_DIR` (default `~/.local/share/sora/wake/`): `melspectrogram.onnx`,
//! `embedding_model.onnx` and the classifier; else the copies the app ships (`app/assets/models/`). Missing
//! models are not an error for the app: voice wake is then off (no Whisper wake check, it billed every word).
use std::collections::VecDeque;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

pub const SR: usize = 16_000;
/// One push of the pipeline: 80 ms, which yields one embedding frame.
pub const FRAME: usize = 1280;
/// Mel frames in an embedding window (8 mel frames of hop = one 80 ms step).
const MEL: usize = 76;
/// Embedding frames in a classifier window (16 × 80 ms = 1.28 s).
const CTX: usize = 16;
const EMB: usize = 96;
/// The mel model pads its input by 3 frames (480 samples) of context.
const MEL_PAD: usize = 480;
const MEL_HISTORY: usize = 970; // 10 s, as openWakeWord keeps
const FEAT_HISTORY: usize = 120;
pub const THRESHOLD: f32 = 0.40;
pub const DEBOUNCE: Duration = Duration::from_millis(1500);

pub struct WakeDetector {
    mel: ort::session::Session,
    mel_in: String,
    emb: ort::session::Session,
    emb_in: String,
    clf: ort::session::Session,
    clf_in: String,
    /// The last second of raw audio (the mel model reads only its tail, with padding).
    raw: VecDeque<i16>,
    /// Samples that do not complete an 80 ms frame yet.
    pending: Vec<i16>,
    /// Mel frames, initialised to ones exactly like `AudioFeatures` in openWakeWord.
    mels: VecDeque<[f32; 32]>,
    feats: VecDeque<[f32; EMB]>,
    last_hit: Option<Instant>,
    score: f32,
    max_score: f32,
}

impl WakeDetector {
    /// Loads the models from `$WAKE_DIR`; `Err` when any of the three is missing or unreadable.
    pub fn load() -> Result<Self, String> {
        Self::load_from(&dir())
    }

    pub fn load_from(dir: &Path) -> Result<Self, String> {
        for f in ["melspectrogram.onnx", "embedding_model.onnx", "hai_sora.onnx"] {
            if !dir.join(f).exists() {
                return Err(format!("{} tidak ada", dir.join(f).display()));
            }
        }
        let env = crate::ort_env()?;
        let open = |name: &str| -> Result<ort::session::Session, String> {
            let p = dir.join(name);
            ort::session::Session::builder(env)
                .map_err(|e| e.to_string())?
                .commit_from_file(&p)
                .map_err(|e| format!("{}: {e}", p.display()))
        };
        let (mel, emb, clf) = (open("melspectrogram.onnx")?, open("embedding_model.onnx")?, open("hai_sora.onnx")?);
        let input = |s: &ort::session::Session| s.inputs().first().map(|i| i.name().to_string()).ok_or_else(|| "model tanpa input".to_string());
        let (mel_in, emb_in, clf_in) = (input(&mel)?, input(&emb)?, input(&clf)?);
        Ok(Self {
            mel,
            mel_in,
            emb,
            emb_in,
            clf,
            clf_in,
            raw: VecDeque::with_capacity(SR),
            pending: Vec::new(),
            mels: std::iter::repeat_n([1.0; 32], MEL).collect(),
            feats: VecDeque::with_capacity(FEAT_HISTORY),
            last_hit: None,
            score: 0.0,
            max_score: 0.0,
        })
    }

    /// The last classifier score (0..1), for logging and the scoring example.
    pub fn score(&self) -> f32 {
        self.score
    }

    /// The highest score since the last call, then resets it (per-utterance diagnostics).
    pub fn take_max(&mut self) -> f32 {
        std::mem::take(&mut self.max_score)
    }

    /// Feeds mic audio at any chunk size. Returns true when the classifier crosses [`THRESHOLD`]
    /// and nothing fired in the last [`DEBOUNCE`].
    pub fn push(&mut self, pcm: &[i16]) -> bool {
        self.pending.extend_from_slice(pcm);
        let mut hit = false;
        while self.pending.len() >= FRAME {
            let frame: Vec<i16> = self.pending.drain(..FRAME).collect();
            self.raw.extend(frame);
            while self.raw.len() > SR {
                self.raw.pop_front();
            }
            hit |= self.frame();
        }
        hit
    }

    /// One 80 ms step of openWakeWord's streaming pipeline.
    fn frame(&mut self) -> bool {
        let n = self.raw.len().min(FRAME + MEL_PAD);
        let audio: Vec<f32> = self.raw.iter().skip(self.raw.len() - n).map(|&s| s as f32).collect();
        let Ok(input) = ort::value::Tensor::from_array(([1usize, n], audio)) else { return false };
        let Ok(out) = self.mel.run(ort::inputs![self.mel_in.as_str() => input]) else { return false };
        let Ok((shape, spec)) = out[0].try_extract_tensor::<f32>() else { return false };
        let bins = *shape.last().unwrap_or(&32) as usize;
        let frames = spec.len().checked_div(bins).unwrap_or(0);
        for f in 0..frames {
            let row = &spec[f * bins..(f + 1) * bins];
            let mut mel = [0.0f32; 32];
            for (m, &v) in mel.iter_mut().zip(row) {
                *m = v / 10.0 + 2.0; // the transform openWakeWord applies to make the mel match TF
            }
            self.mels.push_back(mel);
        }
        while self.mels.len() > MEL_HISTORY {
            self.mels.pop_front();
        }
        // One new embedding per 80 ms chunk, on the window ending at the newest mel frame.
        if self.mels.len() >= MEL {
            let ndx = self.mels.len();
            let mut win = Vec::with_capacity(MEL * 32);
            for m in self.mels.iter().skip(ndx - MEL).take(MEL) {
                win.extend_from_slice(m);
            }
            if let Ok(input) = ort::value::Tensor::from_array(([1usize, MEL, 32, 1], win))
                && let Ok(out) = self.emb.run(ort::inputs![self.emb_in.as_str() => input])
                && let Ok((_, v)) = out[0].try_extract_tensor::<f32>()
                && v.len() >= EMB
            {
                let mut feat = [0.0f32; EMB];
                feat.copy_from_slice(&v[v.len() - EMB..]);
                self.feats.push_back(feat);
                while self.feats.len() > FEAT_HISTORY {
                    self.feats.pop_front();
                }
            }
        }
        if self.feats.len() < CTX {
            return false;
        }
        let mut win = Vec::with_capacity(CTX * EMB);
        for f in self.feats.iter().skip(self.feats.len() - CTX).take(CTX) {
            win.extend_from_slice(f);
        }
        let Ok(input) = ort::value::Tensor::from_array(([1usize, CTX, EMB], win)) else { return false };
        let Ok(out) = self.clf.run(ort::inputs![self.clf_in.as_str() => input]) else { return false };
        let Ok((_, v)) = out[0].try_extract_tensor::<f32>() else { return false };
        self.score = v.first().copied().unwrap_or(0.0);
        self.max_score = self.max_score.max(self.score);
        if self.score < THRESHOLD || self.last_hit.is_some_and(|t| t.elapsed() < DEBOUNCE) {
            return false;
        }
        self.last_hit = Some(Instant::now());
        true
    }
}

/// `$WAKE_DIR`, else `~/.local/share/sora/wake/`.
pub fn dir() -> PathBuf {
    if let Some(d) = std::env::var_os("WAKE_DIR") {
        return PathBuf::from(d);
    }
    let own = crate::home().join(".local/share/sora/wake");
    if own.join("hai_sora.onnx").exists() {
        return own;
    }
    // The app ships the models as Flutter assets next to its exe (Windows, Linux bundle layout).
    // shortcut: macOS keeps them in App.framework/Resources/flutter_assets, add that when the Mac build ships.
    let shipped = std::env::current_exe().ok().and_then(|e| Some(e.parent()?.join("data/flutter_assets/assets/models")));
    shipped.filter(|d| d.join("hai_sora.onnx").exists()).unwrap_or(own)
}

/// 16 kHz mono PCM16 WAV → samples. Stereo keeps the first channel.
pub fn read_wav(path: &Path) -> Result<(u32, Vec<i16>), String> {
    let b = std::fs::read(path).map_err(|e| e.to_string())?;
    if b.len() < 12 || &b[0..4] != b"RIFF" || &b[8..12] != b"WAVE" {
        return Err("bukan file WAV".into());
    }
    let (mut rate, mut ch, mut bits, mut pcm, mut data) = (0u32, 1u16, 16u16, 1u16, None);
    let mut i = 12;
    while i + 8 <= b.len() {
        let n = u32::from_le_bytes(b[i + 4..i + 8].try_into().unwrap()) as usize;
        let Some(body) = b.get(i + 8..i + 8 + n) else { return Err("WAV terpotong".into()) };
        match &b[i..i + 4] {
            b"fmt " if body.len() >= 16 => {
                pcm = u16::from_le_bytes([body[0], body[1]]);
                ch = u16::from_le_bytes([body[2], body[3]]);
                rate = u32::from_le_bytes(body[4..8].try_into().unwrap());
                bits = u16::from_le_bytes([body[14], body[15]]);
            }
            b"data" => data = Some(i + 8),
            _ => {}
        }
        i += 8 + n + (n & 1);
    }
    if (pcm, bits) != (1, 16) {
        return Err(format!("butuh PCM 16-bit, ini format {pcm} {bits}-bit"));
    }
    let d = data.ok_or("WAV tanpa data")?.min(b.len());
    let samples: Vec<i16> = b[d..].chunks_exact(2).map(|c| i16::from_le_bytes([c[0], c[1]])).collect();
    Ok((rate, if ch > 1 { samples.into_iter().step_by(ch as usize).collect() } else { samples }))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn detector() -> Option<WakeDetector> {
        match WakeDetector::load() {
            Ok(d) => Some(d),
            Err(e) => {
                eprintln!("lewati: {e}");
                None
            }
        }
    }

    #[test]
    fn missing_models_are_an_error() {
        let d = std::env::temp_dir().join(format!("sora-wake-{}", std::process::id()));
        let _ = std::fs::create_dir_all(&d);
        assert!(WakeDetector::load_from(&d).is_err());
        let _ = std::fs::remove_dir(&d);
    }

    /// One ONNX Runtime environment per process: the wake sessions and the owner-voice session must
    /// coexist instead of the second `ort::init()` failing.
    #[test]
    fn wake_and_speaker_share_one_ort_env() {
        let Some(d) = detector() else { return };
        let speaker = crate::speaker::Speaker::load().expect("speaker memakai env ort yang sama");
        drop((d, speaker));
    }

    #[test]
    fn silence_scores_low() {
        let Some(mut d) = detector() else { return };
        let mut max = 0.0f32;
        for _ in 0..63 {
            assert!(!d.push(&vec![0; SR / 100]));
            max = max.max(d.score());
        }
        assert!(max < THRESHOLD, "silence scored {max}");
        assert!((d.take_max() - max).abs() < 1e-6, "take_max lagged score");
        assert_eq!(d.take_max(), 0.0, "take_max did not reset");
    }

    #[test]
    fn wav_clip_scores_high() {
        // Optional: WAKE_CLIP=/path/to/phrase.wav (16 kHz mono); skipped when absent.
        let Some(clip) = std::env::var_os("WAKE_CLIP") else { return };
        let (rate, pcm) = read_wav(Path::new(&clip)).expect("baca WAKE_CLIP");
        assert_eq!(rate, SR as u32, "clip harus 16 kHz");
        let Some(mut d) = detector() else { return };
        let mut max = 0.0f32;
        for chunk in pcm.chunks(FRAME) {
            d.push(chunk);
            max = max.max(d.score());
        }
        for _ in 0..20 {
            assert!(!d.push(&[0; FRAME])); // one trailing second lets the window close
            max = max.max(d.score());
        }
        assert!(max >= THRESHOLD, "clip scored {max}");
    }
}
