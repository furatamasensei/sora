//! Silero VAD v6 (MIT): a small ONNX model that says how likely each 32 ms of 16 kHz audio is human
//! speech. It cuts the mic stream into turns ([`Segmenter`]) and gates the saved ones; the energy VAD
//! in `yui_core::vad` stays for the noise level and the barge-in state.
//!
//! The model lives at `$SILERO_VAD`, else `~/.local/share/sora/silero_vad.onnx`. Missing is not an
//! error: the hub keeps the RNNoise gate and the energy utterance cutter.
use std::collections::VecDeque;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use yui_core::vad::Utterance;

/// 16 kHz frame size the v5/v6 models are trained on.
const FRAME: usize = 512;
/// Each step also gets the previous 64 samples as context (the wrapper's `_context`).
const CONTEXT: usize = 64;
/// `state` is 2 × 1 × 128 f32 (v5/v6).
const STATE: usize = 2 * 128;

/// 300 ms of audio from before the first speech frame, so the first syllable isn't clipped.
const PRE_ROLL: usize = 16_000 * 3 / 10;
/// Consecutive frames over the calibrated start threshold that open a turn (~96 ms).
const START_FRAMES: usize = 3;
/// Speech-probability window: ~30 s of 32 ms frames in 20 bins of 0.05.
const CAL_FRAMES: usize = 940;
const CAL_BINS: usize = 20;
/// The median means nothing until the window has a second of it.
const CAL_MIN: usize = 32;
/// Start and end sit this far above the room's own median; the clamps are the only fixed numbers left.
const MARGIN: f32 = 0.15;
const END_MIN: f32 = 0.25;
/// A noisy room must not raise the bar past ordinary speech: the median includes voices, so it can
/// drift up with the noise; keep the start threshold within reach of a normal owner utterance.
const END_MAX: f32 = 0.45;
const START_MIN: f32 = 0.45;
const FRAME_MS: f32 = FRAME as f32 * 1000.0 / 16_000.0;
/// Quiet that ends a turn until the owner's rhythm is learned (450 ms).
const BASE_QUIET_MS: f32 = 450.0;
const MIN_QUIET_MS: f32 = 350.0;
const MAX_QUIET_MS: f32 = 1_200.0;
/// Extra wait when the turn doesn't look finished; see [`Segmenter::turn_looks_complete`].
const GRACE_MS: f32 = 400.0;
/// A turn has no cap: memory is the limit (16 kHz mono ≈ 32 KB/s). Warn once per turn past 10 min.
const LONG_TURN: usize = 16_000 * 600;

/// How long this person pauses mid-sentence. Every resumed pause inside one turn teaches it, and the
/// endpointer waits `1.2 × pause + 200 ms` (350–1200 ms) before ending the next turn.
#[derive(Default)]
pub struct Rhythm {
    resume_ms: Option<f32>,
}

impl Rhythm {
    /// A pause that turned out to be within one turn.
    pub fn heard(&mut self, pause_ms: f32) {
        // a single dropped frame or syllable gap is not a pause worth learning from
        if pause_ms < 100.0 {
            return;
        }
        self.resume_ms = Some(match self.resume_ms {
            None => pause_ms,
            Some(e) => 0.7 * e + 0.3 * pause_ms,
        });
    }

    /// Quiet before a turn ends: learned rhythm, else [`BASE_QUIET_MS`].
    pub fn quiet_ms(&self) -> f32 {
        self.resume_ms.map_or(BASE_QUIET_MS, |e| (1.2 * e + 200.0).clamp(MIN_QUIET_MS, MAX_QUIET_MS))
    }

    fn quiet_frames(&self) -> usize {
        (self.quiet_ms() / FRAME_MS).round() as usize
    }
}

pub struct Silero {
    session: ort::session::Session,
    state: Vec<f32>,
    context: Vec<f32>,
    /// `[context | frame]`, refilled per 32 ms step.
    input: Vec<f32>,
}

impl Silero {
    pub fn load() -> Result<Self, String> {
        Self::load_from(&path())
    }

    pub fn load_from(p: &Path) -> Result<Self, String> {
        if !p.exists() {
            return Err(format!("{} tidak ada", p.display()));
        }
        let env = crate::ort_env()?;
        let session = ort::session::Session::builder(env)
            .map_err(|e| e.to_string())?
            .commit_from_file(p)
            .map_err(|e| format!("{}: {e}", p.display()))?;
        Ok(Self { session, state: vec![0.0; STATE], context: vec![0.0; CONTEXT], input: vec![0.0; CONTEXT + FRAME] })
    }

    fn reset(&mut self) {
        self.state.fill(0.0);
        self.context.fill(0.0);
    }

    /// Speech probability of one ≤512-sample frame, advancing the model state.
    fn frame_prob(&mut self, frame: &[i16]) -> f32 {
        let n = frame.len().min(FRAME);
        self.input[..CONTEXT].copy_from_slice(&self.context);
        for (f, &s) in self.input[CONTEXT..].iter_mut().zip(&frame[..n]) {
            *f = s as f32 / 32768.0;
        }
        self.input[CONTEXT + n..].fill(0.0);
        self.context.copy_from_slice(&self.input[self.input.len() - CONTEXT..]);
        let audio = match ort::value::Tensor::from_array(([1usize, CONTEXT + FRAME], self.input.clone())) {
            Ok(v) => v,
            Err(_) => return 0.0,
        };
        let st = match ort::value::Tensor::from_array(([2usize, 1, 128], self.state.clone())) {
            Ok(v) => v,
            Err(_) => return 0.0,
        };
        let Ok(sr) = ort::value::Tensor::from_array(((), vec![16_000i64])) else { return 0.0 };
        let Ok(out) = self.session.run(ort::inputs!["input" => audio, "state" => st, "sr" => sr]) else { return 0.0 };
        let Ok((_, prob)) = out[0].try_extract_tensor::<f32>() else { return 0.0 };
        let prob = prob.first().copied().unwrap_or(0.0);
        if let Ok((_, next)) = out[1].try_extract_tensor::<f32>() {
            self.state.copy_from_slice(&next[..STATE.min(next.len())]);
        }
        prob
    }

    /// Highest speech probability over the 512-sample frames of a clip, leaving the streaming state
    /// as it was: this is a look at a saved utterance, not a step of the live one.
    pub fn speech_prob(&mut self, pcm16k: &[i16]) -> f32 {
        let (state, context) = (self.state.clone(), self.context.clone());
        self.reset();
        let mut max = 0.0f32;
        for chunk in pcm16k.chunks(FRAME) {
            max = max.max(self.frame_prob(chunk));
        }
        self.state = state;
        self.context = context;
        max
    }
}

/// Where this room's speech probabilities actually sit, so the turn boundaries follow the room instead of
/// a fixed 0.35/0.5 that random noise straddles and splits turns at random. The median of the last ~30 s
/// is the non-speech level (people speak less than half the time); start and end hang a margin above it.
struct Calibration {
    counts: [u16; CAL_BINS],
    /// Bin of each frame, oldest at `next` once the window is full.
    ring: [u8; CAL_FRAMES],
    next: usize,
    len: usize,
    start: f32,
    end: f32,
    /// The pair last printed, so a shift is logged once and not every frame.
    logged: Option<(f32, f32)>,
}

impl Calibration {
    fn new() -> Self {
        Self {
            counts: [0; CAL_BINS],
            ring: [0; CAL_FRAMES],
            next: 0,
            len: 0,
            // an unknown room: the low end of the clamps, no magic threshold
            start: START_MIN,
            end: END_MIN,
            logged: None,
        }
    }

    /// Records one frame's probability and moves the thresholds with it.
    fn push(&mut self, prob: f32) {
        let bin = ((prob.clamp(0.0, 0.999) * CAL_BINS as f32) as usize).min(CAL_BINS - 1);
        if self.len == CAL_FRAMES {
            self.counts[self.ring[self.next] as usize] -= 1;
        } else {
            self.len += 1;
        }
        self.ring[self.next] = bin as u8;
        self.counts[bin] += 1;
        self.next = (self.next + 1) % CAL_FRAMES;
        if self.len < CAL_MIN {
            return;
        }
        let baseline = self.median();
        self.end = (baseline + MARGIN).clamp(END_MIN, END_MAX);
        self.start = START_MIN.max(self.end + MARGIN);
        let moved = self.logged.is_none_or(|(s, e)| (s - self.start).abs() > 0.05 || (e - self.end).abs() > 0.05);
        if moved {
            self.logged = Some((self.start, self.end));
            eprintln!("👂 VAD ambang: mulai {:.2}, selesai {:.2}", self.start, self.end);
        }
    }

    /// Lower edge of the median bin: 0.05 resolution, which is all a threshold needs.
    fn median(&self) -> f32 {
        let mut seen = 0usize;
        for (i, &n) in self.counts.iter().enumerate() {
            seen += n as usize;
            if seen * 2 > self.len {
                return i as f32 / CAL_BINS as f32;
            }
        }
        0.0
    }
}

/// Streaming segmentation into turns: speech opens one (3 consecutive frames over the calibrated start
/// threshold), silence closes it once the quiet window elapses. A pause shorter than that is one turn's
/// natural rhythm, not two utterances — like waiting for someone to finish. There is no minimum: a 200 ms
/// "ya" is a turn.
pub struct Segmenter {
    vad: Silero,
    frame: Vec<i16>,
    /// Audio from before the start, kept while silent.
    pre: VecDeque<i16>,
    pcm: Vec<i16>,
    in_speech: bool,
    speech_run: usize,
    silence_run: usize,
    /// This ear's room: its own median, its own thresholds.
    cal: Calibration,
    /// Shared by both ears: one rhythm for the one person talking.
    rhythm: Arc<Mutex<Rhythm>>,
    /// The long-turn warning is once per turn, not per frame.
    warned: bool,
    /// This turn just cut Sora off: wait longer before ending it (see [`Segmenter::hold`]).
    patient: bool,
}

impl Segmenter {


    pub fn new(vad: Silero) -> Self {
        Self::sharing(vad, Arc::new(Mutex::new(Rhythm::default())))
    }

    pub fn sharing(vad: Silero, rhythm: Arc<Mutex<Rhythm>>) -> Self {
        Self {
            vad,
            frame: Vec::with_capacity(FRAME),
            pre: VecDeque::with_capacity(PRE_ROLL + START_FRAMES * FRAME),
            pcm: Vec::with_capacity(16_000 * 5),
            in_speech: false,
            speech_run: 0,
            silence_run: 0,
            cal: Calibration::new(),
            rhythm,
            warned: false,
            patient: false,
        }
    }

    /// Speech probability of a finished clip (the post-hoc gate); the live state is untouched.
    pub fn prob(&mut self, pcm: &[i16]) -> f32 {
        self.vad.speech_prob(pcm)
    }

    /// Inside a turn right now (it opened and has not ended yet).
    pub fn speaking(&self) -> bool {
        self.in_speech
    }

    /// The turn in progress just interrupted the reply: people pause right after cutting in ("eh…
    /// maksud gua…"); measured, the turn ended 0.2 s after the cut and the rest became a second turn.
    pub fn hold(&mut self) {
        self.patient = self.in_speech;
    }

    /// The turn in progress so far, pre-roll included.
    pub fn current(&self) -> &[i16] {
        &self.pcm
    }

    /// Feed mic audio (16 kHz mono); returns the turns that just ended.
    pub fn push(&mut self, samples: &[i16]) -> Vec<Utterance> {
        let mut out = vec![];
        for &s in samples {
            self.frame.push(s);
            if self.frame.len() < FRAME {
                continue;
            }
            let mut f = std::mem::take(&mut self.frame);
            let done = self.on_frame(&f);
            f.clear();
            self.frame = f;
            out.extend(done);
        }
        out
    }

    fn on_frame(&mut self, f: &[i16]) -> Option<Utterance> {
        let prob = self.vad.frame_prob(f);
        self.cal.push(prob);
        // Threshold follows this room's own noise level: no fixed probability decides a turn.
        let speech = prob > if self.in_speech { self.cal.end } else { self.cal.start };
        if !self.in_speech {
            self.speech_run = if speech { self.speech_run + 1 } else { 0 };
            self.pre.extend(f);
            while self.pre.len() > PRE_ROLL + START_FRAMES * FRAME {
                self.pre.pop_front();
            }
            if self.speech_run < START_FRAMES {
                return None;
            }
            self.in_speech = true;
            self.silence_run = 0;
            // Drop the extra history: the turn starts exactly PRE_ROLL before the first speech frame.
            while self.pre.len() > PRE_ROLL + self.speech_run * FRAME {
                self.pre.pop_front();
            }
            self.pcm.extend(self.pre.drain(..));
            return None;
        }
        // Quiet audio stays in the turn too: a resume continues the same sentence, not a new one.
        self.pcm.extend_from_slice(f);
        if speech {
            if self.silence_run > 0 {
                self.rhythm.lock().unwrap().heard(self.silence_run as f32 * FRAME_MS);
            }
            self.silence_run = 0;
            if !self.warned && self.pcm.len() > LONG_TURN {
                self.warned = true;
                eprintln!("⚠️  satu giliran bicara > 10 menit ({} MB): menunggu jeda, bukan memotong", self.pcm.len() * 2 / 1_000_000);
            }
            return None;
        }
        self.silence_run += 1;
        let need = {
            let rhythm = self.rhythm.lock().unwrap();
            let grace = if self.patient {
                (MAX_QUIET_MS / FRAME_MS).round() as usize
            } else if self.turn_looks_complete() {
                0
            } else {
                (GRACE_MS / FRAME_MS).round() as usize
            };
            rhythm.quiet_frames() + grace
        };
        if self.silence_run < need {
            return None;
        }
        let tail = self.silence_run;
        self.in_speech = false;
        self.speech_run = 0;
        self.silence_run = 0;
        self.warned = false;
        self.patient = false;
        let pcm = std::mem::replace(&mut self.pcm, Vec::with_capacity(16_000 * 5));
        Some(Utterance { pcm, tail_secs: tail as f32 * FRAME_MS / 1000.0 })
    }

    /// Whether the turn already sounds finished, so it may commit at the base quiet window instead of
    /// waiting [`GRACE_MS`] more. Nothing carries a partial transcript here yet; with one, this is where
    /// its last word is checked (a full stop or a question word ends the turn early).
    fn turn_looks_complete(&self) -> bool {
        true
    }
}

/// `$SILERO_VAD`, else `~/.local/share/sora/silero_vad.onnx`.
pub fn path() -> PathBuf {
    if let Some(p) = std::env::var_os("SILERO_VAD") {
        return PathBuf::from(p);
    }
    PathBuf::from(std::env::var("HOME").unwrap_or_else(|_| ".".into())).join(".local/share/sora/silero_vad.onnx")
}

#[cfg(test)]
mod tests {
    use super::*;

    fn vad() -> Option<Silero> {
        match Silero::load() {
            Ok(v) => Some(v),
            Err(e) => {
                eprintln!("lewati: {e}");
                None
            }
        }
    }

    /// `/tmp/opencode/wake/hey_jarvis.wav` (16 kHz mono PCM16) or nothing.
    fn clip() -> Option<Vec<i16>> {
        let p = std::env::var_os("SILERO_CLIP")
            .map(PathBuf::from)
            .unwrap_or_else(|| PathBuf::from("/tmp/opencode/wake/hey_jarvis.wav"));
        if !p.exists() {
            eprintln!("lewati: {} tidak ada", p.display());
            return None;
        }
        let (rate, pcm) = crate::wake::read_wav(&p).expect("baca clip");
        assert_eq!(rate, 16_000, "clip harus 16 kHz");
        Some(pcm)
    }

    fn silence(n: usize) -> Vec<i16> {
        // A quiet room, not digital zero: the model sees the same context it would live.
        (0..n).map(|i| ((i * 7919) % 60) as i16 - 30).collect()
    }

    /// The `n` samples with the most energy: a 200 ms "ya" out of the clip.
    fn loudest(pcm: &[i16], n: usize) -> Vec<i16> {
        let n = n.min(pcm.len());
        let energy = |o: usize| pcm[o..o + n].iter().map(|&s| (s as i64).abs()).sum::<i64>();
        let mut best = (0, energy(0));
        for o in (n / 2..=pcm.len() - n).step_by(n / 4 + 1) {
            let e = energy(o);
            if e > best.1 {
                best = (o, e);
            }
        }
        pcm[best.0..best.0 + n].to_vec()
    }

    /// The clip without its quiet tail, so the pause a test adds is the whole pause.
    fn words(pcm: &[i16]) -> &[i16] {
        let end = pcm.iter().rposition(|&s| s.abs() > 200).map_or(0, |i| i + 1);
        &pcm[..end]
    }

    /// Quiet frames that end a turn before the rhythm is learned.
    fn quiet_frames() -> usize {
        (BASE_QUIET_MS / FRAME_MS).round() as usize
    }

    #[test]
    fn missing_model_is_an_error() {
        let p = std::env::temp_dir().join("sora-silero-tidak-ada.onnx");
        assert!(Silero::load_from(&p).is_err());
    }

    #[test]
    fn silence_scores_low() {
        let Some(mut v) = vad() else { return };
        assert!(v.speech_prob(&vec![0; 16_000]) < 0.5);
    }

    #[test]
    fn speech_scores_high() {
        let Some(mut v) = vad() else { return };
        let Some(pcm) = clip() else { return };
        let prob = v.speech_prob(&pcm);
        assert!(prob > 0.5, "clip scored {prob}");
    }

    #[test]
    fn clip_then_silence_is_one_utterance() {
        let Some(v) = vad() else { return };
        let Some(clip) = clip() else { return };
        let mut seg = Segmenter::new(v);
        let mut out = seg.push(&silence(16_000));
        out.extend(seg.push(&clip));
        out.extend(seg.push(&silence(16_000)));
        assert_eq!(out.len(), 1, "expected one utterance, got {}", out.len());
        let u = &out[0];
        // 300 ms pre-roll + the clip + the quiet window kept (448 ms), less a quiet head/tail of the
        // clip the model may not score as speech.
        let want = PRE_ROLL + clip.len() + quiet_frames() * FRAME;
        assert!(u.pcm.len() < want + FRAME, "{} vs {want}: utterance ran long", u.pcm.len());
        assert!(u.pcm.len() > want - 8_000, "{} vs {want}: speech cut", u.pcm.len());
        assert!((u.tail_secs - BASE_QUIET_MS / 1000.0).abs() < 0.05, "{}", u.tail_secs);
    }

    /// A 200 ms "ya" is a command, not a click: there is no minimum turn length.
    #[test]
    fn short_ya_is_a_turn() {
        let Some(v) = vad() else { return };
        let Some(clip) = clip() else { return };
        let ya = loudest(&clip, 16_000 / 5);
        let mut seg = Segmenter::new(v);
        let mut out = seg.push(&silence(16_000));
        out.extend(seg.push(&ya));
        assert!(out.is_empty(), "200 ms is too short to keep");
        out.extend(seg.push(&silence(16_000)));
        assert_eq!(out.len(), 1, "expected one turn, got {}", out.len());
    }

    /// A 300 ms pause mid-sentence continues the same turn (pause-resume), commits only after the window.
    #[test]
    fn pause_then_resume_is_one_turn() {
        let Some(v) = vad() else { return };
        let Some(clip) = clip() else { return };
        let clip = words(&clip);
        let mut seg = Segmenter::new(v);
        let mut out = seg.push(&silence(16_000));
        out.extend(seg.push(clip));
        out.extend(seg.push(&silence(16_000 * 3 / 10)));
        assert!(out.is_empty(), "committed during a 300 ms pause");
        out.extend(seg.push(clip));
        out.extend(seg.push(&silence(16_000)));
        assert_eq!(out.len(), 1, "expected one turn, got {}", out.len());
    }

    /// A 700 ms pause is longer than the default window, so it takes a learned rhythm to wait it out.
    #[test]
    fn learned_rhythm_merges_a_700_ms_pause() {
        let Some(v) = vad() else { return };
        let Some(clip) = clip() else { return };
        let clip = words(&clip);
        let rhythm = Arc::new(Mutex::new(Rhythm::default()));
        rhythm.lock().unwrap().heard(700.0);
        let mut seg = Segmenter::sharing(v, rhythm);
        let mut out = seg.push(&silence(16_000));
        out.extend(seg.push(clip));
        out.extend(seg.push(&silence(16_000 * 7 / 10)));
        assert!(out.is_empty(), "closed a 700 ms pause the rhythm said to wait out");
        out.extend(seg.push(clip));
        out.extend(seg.push(&silence(16_000 * 2)));
        assert_eq!(out.len(), 1, "expected one turn, got {}", out.len());
    }

    #[test]
    fn learned_pause_raises_the_quiet_window() {
        let mut r = Rhythm::default();
        assert_eq!(r.quiet_ms(), BASE_QUIET_MS);
        r.heard(700.0);
        assert!(r.quiet_ms() > 1_000.0, "{}", r.quiet_ms());
        r.heard(5_000.0);
        assert!(r.quiet_ms() <= MAX_QUIET_MS, "{}", r.quiet_ms());
    }

    #[test]
    fn pre_roll_starts_300_ms_before_speech() {
        let Some(v) = vad() else { return };
        let Some(clip) = clip() else { return };
        let mut seg = Segmenter::new(v);
        let lead = silence(16_000);
        let mut out = seg.push(&lead);
        out.extend(seg.push(&clip));
        out.extend(seg.push(&silence(16_000)));
        assert_eq!(out.len(), 1, "expected one utterance, got {}", out.len());
        // The head is the lead-in's audio from ~PRE_ROLL before the clip's first sample (± one frame:
        // the pre-roll is a whole number of 512-sample frames).
        let head = &out[0].pcm[..1024];
        let want = lead.len() - PRE_ROLL;
        let off = (want - FRAME..want + FRAME).find(|&o| lead[o..o + 1024] == *head);
        assert!(off.is_some(), "no 300 ms pre-roll: utterance does not start in the lead-in");
    }

    /// A noisy room: median 0.30, so the turn opens at ~0.60 and ends at ~0.45, and speech still cuts one.
    #[test]
    fn calibration_follows_a_noisy_room() {
        let mut cal = Calibration::new();
        for _ in 0..600 {
            cal.push(0.30);
        }
        assert!((cal.end - 0.45).abs() < 0.03, "end {}", cal.end);
        assert!((cal.start - 0.60).abs() < 0.03, "start {}", cal.start);
        // speech less than half the window does not drag the median up
        for _ in 0..300 {
            cal.push(0.80);
        }
        assert!((cal.start - 0.60).abs() < 0.05, "start drifted with speech: {}", cal.start);
        assert!(0.80 > cal.start, "speech must still open a turn");
        assert!(0.40 < cal.end, "noise must not hold it open");
    }

    /// A quiet room hits the low clamps.
    #[test]
    fn calibration_bottoms_out_in_a_quiet_room() {
        let mut cal = Calibration::new();
        for _ in 0..600 {
            cal.push(0.02);
        }
        assert!((cal.start - START_MIN).abs() < 0.01, "start {}", cal.start);
        assert!((cal.end - 0.25).abs() < 0.01, "end {}", cal.end);
    }

    /// The live failure: noise wandering around 0.35 must not open a turn on its own.
    #[test]
    fn noise_around_a_fixed_threshold_makes_no_turn() {
        let mut cal = Calibration::new();
        let mut x = 1u32;
        for _ in 0..CAL_FRAMES {
            x = x.wrapping_mul(1_103_515_245).wrapping_add(12_345);
            let p = 0.30 + ((x >> 24) as f32 / 255.0) * 0.10; // 0.30..0.40
            cal.push(p);
            assert!(p <= cal.start, "{p} crossed the start threshold {}", cal.start);
        }
    }

    #[test]
    fn tone_and_noise_make_no_utterance() {
        let Some(v) = vad() else { return };
        let mut seg = Segmenter::new(v);
        let tone: Vec<i16> = (0..16_000 * 2).map(|i| ((i as f32 * 0.17).sin() * 9000.0) as i16).collect();
        let noise: Vec<i16> = (0..16_000 * 2).map(|i| (((i as u32).wrapping_mul(1_103_515_245).wrapping_add(12_345) >> 20) as i16) - 2048).collect();
        assert!(seg.push(&tone).is_empty());
        assert!(seg.push(&silence(16_000)).is_empty());
        assert!(seg.push(&noise).is_empty());
        assert!(seg.push(&silence(16_000)).is_empty());
    }
}

