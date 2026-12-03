//! Owner voice check ("Voice Match"), the parts every device shares: WeSpeaker features (Kaldi fbank),
//! the 1.5 s parts an utterance is judged in, voiceprints and enrollment. Running the model itself is
//! the platform's [`Embed`] (ONNX Runtime on computers, tract on phones); the glasses compute the
//! features and let a linked phone run the model.

pub const MELS: usize = 80;
const WIN: usize = 400; // 25 ms
const HOP: usize = 160; // 10 ms
const NFFT: usize = 512;
/// Longer clips add little to the voiceprint but cost CPU.
const MAX_SAMPLES: usize = protocol::MIC_RATE as usize * 6;
/// Fewer frames than this (0.4 s) give no usable voiceprint.
pub const MIN_FRAMES: usize = 40;
/// Window for checking who is speaking: long enough for a stable voiceprint, short enough that a
/// second voice in the same utterance gets its own window.
pub const PART: usize = protocol::MIC_RATE as usize * 3 / 2;

pub const ENROLL_TAKES: usize = 5;

/// What the owner reads aloud for each enrollment take, in the app's language (`lang`: "id", "en", "pt"; any
/// other reads English). The same string is Whisper's prompt and the exact-words check, so the screen and the
/// check always use this one line.
pub fn enroll_lines(wake: &str, lang: &str) -> [String; ENROLL_TAKES] {
    match lang {
        // A lone short word is hard for Whisper to catch; "hai sora" is still the wake phrase.
        "id" => [
            format!("hai {wake}"),
            format!("{wake}, ini apa?"),
            format!("{wake}, cari kafe terdekat"),
            format!("{wake}, terjemahkan tulisan ini"),
            format!("{wake}, gimana cuaca hari ini?"),
        ],
        "pt" => [
            format!("oi {wake}"),
            format!("{wake}, o que é isso?"),
            format!("{wake}, encontre o café mais próximo"),
            format!("{wake}, traduza este texto"),
            format!("{wake}, como está o tempo hoje?"),
        ],
        _ => [
            format!("hey {wake}"),
            format!("{wake}, what is this?"),
            format!("{wake}, find the nearest cafe"),
            format!("{wake}, translate this text"),
            format!("{wake}, how is the weather today?"),
        ],
    }
}

/// The model: (row-major frames x MELS) features in, raw embedding out.
pub trait Embed {
    fn embed_features(&mut self, feats: &[f32], frames: usize) -> Result<Vec<f32>, String>;

    /// L2-normalised voiceprint of a 16 kHz clip.
    fn embed(&mut self, pcm: &[i16]) -> Result<Vec<f32>, String> {
        let (f, n) = features(pcm);
        if n < MIN_FRAMES {
            return Err("ucapan terlalu pendek untuk dikenali suaranya".into());
        }
        self.embed_features(&f, n).map(normalize)
    }

    /// Keeps only the parts of `pcm` spoken by the owner. Returns (owner audio, score per part).
    fn owner_parts(&mut self, pcm: &[i16], vp: &Voiceprint) -> (Vec<i16>, Vec<f32>) {
        let mut keep = vec![];
        let mut scores = vec![];
        for p in parts(pcm) {
            // Too short to embed (a lone syllable): can't tell, so not trusted.
            let s = self.embed(p).map_or(0.0, |e| cosine(&e, &vp.emb));
            scores.push(s);
            if s >= vp.threshold {
                keep.extend_from_slice(p);
            }
        }
        (keep, scores)
    }
}

/// The model in pure Rust (no native library to ship), for phones.
#[cfg(feature = "tract")]
pub struct Tract(std::sync::Arc<tract_onnx::prelude::TypedSimplePlan>);

#[cfg(feature = "tract")]
impl Tract {
    pub fn load(model: &[u8]) -> Result<Self, String> {
        use tract_onnx::prelude::*;
        let e = |e: TractError| format!("model suara gagal dimuat: {e}");
        let mut m = tract_onnx::onnx().model_for_read(&mut std::io::Cursor::new(model)).map_err(e)?;
        let t = m.symbols.sym("T");
        m.set_input_fact(0, f32::fact(&[1.to_dim(), t.to_dim(), MELS.to_dim()]).into()).map_err(e)?;
        Ok(Self(m.into_optimized().map_err(e)?.into_runnable().map_err(e)?))
    }
}

#[cfg(feature = "tract")]
impl Embed for Tract {
    fn embed_features(&mut self, feats: &[f32], frames: usize) -> Result<Vec<f32>, String> {
        use tract_onnx::prelude::*;
        let x = Tensor::from_shape(&[1, frames, MELS], feats).map_err(|e| e.to_string())?;
        let out = self.0.run(tvec!(x.into())).map_err(|e| e.to_string())?;
        Ok(out[0].to_plain_array_view::<f32>().map_err(|e| e.to_string())?.iter().copied().collect())
    }
}

/// `pcm` cut into [`PART`]s; a trailing scrap shorter than half a part joins the previous one.
pub fn parts(pcm: &[i16]) -> Vec<&[i16]> {
    let mut parts: Vec<&[i16]> = pcm.chunks(PART).collect();
    if parts.len() > 1 && parts.last().is_some_and(|p| p.len() < PART / 2) {
        let n = parts.len();
        parts[n - 2] = &pcm[(n - 2) * PART..];
        parts.pop();
    }
    parts
}

/// Model input for a clip: mean-normalised log mel filterbank, (row-major T x MELS, T).
pub fn features(pcm: &[i16]) -> (Vec<f32>, usize) {
    static MEL: std::sync::OnceLock<Vec<Vec<(usize, f32)>>> = std::sync::OnceLock::new();
    let (mut f, n) = fbank(&pcm[..pcm.len().min(MAX_SAMPLES)], MEL.get_or_init(mel_bank));
    mean_normalize(&mut f, n);
    (f, n)
}

/// Features as bytes for a slow link (glasses -> phone over Bluetooth): 0.1 steps, ±12.7. After mean
/// normalisation the values sit within about ±10.
pub fn quantize(f: &[f32]) -> Vec<u8> {
    f.iter().map(|v| (v * 10.0).round().clamp(-127.0, 127.0) as i8 as u8).collect()
}

pub fn dequantize(b: &[u8]) -> Vec<f32> {
    b.iter().map(|&v| v as i8 as f32 / 10.0).collect()
}

pub fn cosine(a: &[f32], b: &[f32]) -> f32 {
    a.iter().zip(b).map(|(x, y)| x * y).sum()
}

pub fn normalize(mut v: Vec<f32>) -> Vec<f32> {
    let n = v.iter().map(|x| x * x).sum::<f32>().sqrt().max(1e-9);
    v.iter_mut().for_each(|x| *x /= n);
    v
}

/// The owner's enrolled voice.
#[derive(Clone, Debug, PartialEq)]
pub struct Voiceprint {
    pub emb: Vec<f32>,
    pub threshold: f32,
}

impl Voiceprint {
    /// Mean of the enrollment voiceprints; threshold starts a margin below the least similar sample
    /// (leave-one-out), so the owner's own takes pass but other voices, which score far lower, don't.
    pub fn enroll(embs: &[Vec<f32>]) -> Self {
        let mean = |skip: Option<usize>| {
            let mut m = vec![0f32; embs[0].len()];
            for (_, e) in embs.iter().enumerate().filter(|(i, _)| Some(*i) != skip) {
                m.iter_mut().zip(e).for_each(|(a, b)| *a += b);
            }
            normalize(m)
        };
        let worst = (0..embs.len()).map(|i| cosine(&embs[i], &mean(Some(i)))).fold(1f32, f32::min);
        // Measured on this mic: owner 0.69-0.85, other people 0.05-0.21; short wake phrases score lower.
        Self { emb: mean(None), threshold: (worst - 0.2).clamp(0.35, 0.6) }
    }

    /// 4 decimals (cosines don't move): ~2 KB, under the glasses' 4000-byte NVS string limit and quick
    /// over Bluetooth (full f32 precision made 4.6 KB: "ESP_ERR_NVS_VALUE_TOO_LONG").
    pub fn to_json(&self) -> String {
        let emb: Vec<String> = self.emb.iter().map(|x| format!("{x:.4}")).collect();
        format!("{{\"emb\":[{}],\"threshold\":{:.4}}}", emb.join(","), self.threshold)
    }

    pub fn from_json(s: &str) -> Option<Self> {
        let v: serde_json::Value = serde_json::from_str(s).ok()?;
        let emb: Vec<f32> = v["emb"].as_array()?.iter().filter_map(|x| x.as_f64().map(|x| x as f32)).collect();
        (emb.len() == 256).then(|| Self { emb, threshold: v["threshold"].as_f64().unwrap_or(0.5) as f32 })
    }
}

/// Kaldi-style log mel filterbank (25/10 ms, Hamming, pre-emphasis 0.97, DC removed, int16 scale): the
/// features WeSpeaker was trained on (plus `mean_normalize`). Returns (row-major T x 80, T).
fn fbank(pcm: &[i16], mel: &[Vec<(usize, f32)>]) -> (Vec<f32>, usize) {
    if pcm.len() < WIN {
        return (vec![], 0);
    }
    let frames = 1 + (pcm.len() - WIN) / HOP;
    let window: Vec<f32> = (0..WIN).map(|i| 0.54 - 0.46 * (std::f32::consts::TAU * i as f32 / (WIN - 1) as f32).cos()).collect();
    let (cos, sin): (Vec<f32>, Vec<f32>) =
        (0..NFFT).map(|k| std::f32::consts::TAU * k as f32 / NFFT as f32).map(|a| (a.cos(), a.sin())).unzip();
    let mut out = Vec::with_capacity(frames * MELS);
    let mut x = [0f32; WIN];
    let mut power = vec![0f32; NFFT / 2];
    for f in 0..frames {
        let s = &pcm[f * HOP..f * HOP + WIN];
        let mean = s.iter().map(|&v| v as f32).sum::<f32>() / WIN as f32;
        for (i, &v) in s.iter().enumerate() {
            x[i] = v as f32 - mean;
        }
        for i in (1..WIN).rev() {
            x[i] -= 0.97 * x[i - 1];
        }
        x[0] -= 0.97 * x[0];
        for i in 0..WIN {
            x[i] *= window[i];
        }
        // Direct DFT of the 400 non-zero samples (zero-padded to 512): ~100 µs/frame, no FFT crate needed.
        for (k, p) in power.iter_mut().enumerate() {
            let (mut re, mut im) = (0f32, 0f32);
            for (n, &v) in x.iter().enumerate() {
                let idx = (k * n) % NFFT;
                re += v * cos[idx];
                im -= v * sin[idx];
            }
            *p = re * re + im * im;
        }
        out.extend(mel.iter().map(|w| w.iter().map(|&(k, g)| power[k] * g).sum::<f32>().max(f32::EPSILON).ln()));
    }
    (out, frames)
}

/// Per-utterance mean removal per mel band (CMN), cancels the mic's and room's frequency colouring.
fn mean_normalize(f: &mut [f32], frames: usize) {
    for m in 0..MELS {
        let avg = (0..frames).map(|t| f[t * MELS + m]).sum::<f32>() / frames as f32;
        (0..frames).for_each(|t| f[t * MELS + m] -= avg);
    }
}

/// Triangular mel filters on Kaldi's mel scale, 20 Hz .. Nyquist, as sparse (fft bin, weight) lists.
fn mel_bank() -> Vec<Vec<(usize, f32)>> {
    let mel = |f: f32| 1127.0 * (1.0 + f / 700.0).ln();
    let (lo, hi) = (mel(20.0), mel(protocol::MIC_RATE as f32 / 2.0));
    let step = (hi - lo) / (MELS + 1) as f32;
    (0..MELS)
        .map(|m| {
            let (l, c, r) = (lo + m as f32 * step, lo + (m + 1) as f32 * step, lo + (m + 2) as f32 * step);
            (0..NFFT / 2)
                .filter_map(|k| {
                    let f = mel(k as f32 * protocol::MIC_RATE as f32 / NFFT as f32);
                    let w = if f > l && f <= c { (f - l) / (c - l) } else if f > c && f < r { (r - f) / (r - c) } else { 0.0 };
                    (w > 0.0).then_some((k, w))
                })
                .collect()
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fbank_puts_a_tone_in_the_right_mel_band() {
        let mel = mel_bank();
        let pcm: Vec<i16> = (0..16000).map(|i| ((i as f32 * std::f32::consts::TAU * 1000.0 / 16000.0).sin() * 8000.0) as i16).collect();
        let (f, n) = fbank(&pcm, &mel);
        assert_eq!((n, f.len()), (98, 98 * MELS));
        let loudest = (0..MELS).max_by(|&a, &b| f[50 * MELS + a].total_cmp(&f[50 * MELS + b])).unwrap();
        // 1 kHz = FFT bin 32: the loudest band must be the filter that weights bin 32 most.
        let expected = (0..MELS)
            .max_by(|&a, &b| {
                let g = |m: usize| mel[m].iter().find(|(k, _)| *k == 32).map_or(0.0, |x| x.1);
                g(a).total_cmp(&g(b))
            })
            .unwrap();
        assert_eq!(loudest, expected);
    }

    #[test]
    fn quantized_features_round_trip_within_a_step() {
        let f = vec![-9.87, 0.0, 0.04, 3.21, 12.6];
        let back = dequantize(&quantize(&f));
        assert!(f.iter().zip(&back).all(|(a, b)| (a - b).abs() <= 0.05 + 1e-6), "{back:?}");
    }

    #[test]
    fn json_round_trip() {
        let v = Voiceprint { emb: vec![0.0625; 256], threshold: 0.42 };
        assert_eq!(Voiceprint::from_json(&v.to_json()), Some(v));
        let wide = Voiceprint { emb: vec![-0.123456; 256], threshold: 0.4 };
        assert!(wide.to_json().len() < 3000, "{}", wide.to_json().len());
    }

    #[test]
    fn enroll_threshold_sits_below_own_samples() {
        let e = |v: [f32; 3]| normalize(v.iter().copied().chain(std::iter::repeat(0.0)).take(256).collect());
        let embs = vec![e([1.0, 0.1, 0.0]), e([1.0, 0.0, 0.1]), e([0.9, 0.1, 0.1])];
        let vp = Voiceprint::enroll(&embs);
        assert!(embs.iter().all(|x| cosine(x, &vp.emb) > vp.threshold));
        assert!(cosine(&e([0.0, 1.0, 0.0]), &vp.emb) < vp.threshold);
    }
}
