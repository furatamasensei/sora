//! Echo cancelling inside the app: the speaker callback hands over what it plays (`push_render`), the mic
//! subtracts it (WebRTC AEC3 via sonora), so the laptop mic no longer hears Sora's own reply and any speech
//! over it is the user. Nothing in the OS audio setup changes.

use std::collections::VecDeque;
use sonora::config::EchoCanceller;
use sonora::{AudioProcessing, Config, StreamConfig};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Mutex;

/// Reference queued at most this long (16 kHz samples). What the mic hasn't taken by then is dropped: a
/// reference later than its echo can't be cancelled, and with no mic reading it is stale anyway.
// shortcut: 200 ms covers this laptop's measured ~100 ms backlog (speaker prefill + mic block); raise if a device's latency exceeds it.
pub const MAX_REF: usize = crate::pcm::MIC_RATE as usize / 5;

static REF: Mutex<VecDeque<f32>> = Mutex::new(VecDeque::new());

/// 10 ms at 16 kHz: the frame the canceller works in.
const FRAME: usize = crate::pcm::MIC_RATE as usize / 100;

/// 10 ms frames of audible reference the current canceller has had (see `warmed`).
static HEARD: AtomicUsize = AtomicUsize::new(0);
/// ~3 s of the speaker: before that the canceller hasn't converged (measured on the phone: the first reply's
/// first second went 4918 → 2413 RMS; replies after ~2 s of sound started 16 dB down).
const WARM_FRAMES: usize = 300;

/// The canceller has heard enough of the speaker to trust the mic over the reply (barge-in on any speech).
pub fn warmed() -> bool {
    HEARD.load(Ordering::Relaxed) >= WARM_FRAMES
}

/// Appends what the speaker stream just played (16 kHz mono; the app mixes every sound into one speaker stream first).
pub fn push_render(x: &[f32]) {
    let mut r = REF.lock().unwrap_or_else(|e| e.into_inner());
    r.extend(x);
    let over = r.len().saturating_sub(MAX_REF);
    r.drain(..over);
}

/// The next 10 ms of reference (zeros where nothing played).
fn next_frame(r: &mut [f32; FRAME]) {
    let mut q = REF.lock().unwrap_or_else(|e| e.into_inner());
    let n = q.len().min(FRAME);
    r[..n].iter_mut().zip(q.drain(..n)).for_each(|(d, s)| *d = s);
    r[n..].fill(0.0);
}

pub struct Aec {
    apm: AudioProcessing,
    /// Mic samples short of a whole frame, carried to the next block.
    pending: Vec<f32>,
}

impl Aec {
    pub fn new() -> Self {
        // AEC only: WebRTC's noise suppression / gain control / high-pass changed the voice enough to fail the
        // voiceprint (measured with PipeWire's copy, 0.63 → 0.38)
        let cfg = Config { echo_canceller: Some(EchoCanceller { enforce_high_pass_filtering: false, ..Default::default() }), ..Default::default() };
        let sc = StreamConfig::new(crate::pcm::MIC_RATE, 1);
        HEARD.store(0, Ordering::Relaxed);
        Self { apm: AudioProcessing::builder().config(cfg).capture_config(sc).render_config(sc).build(), pending: Vec::with_capacity(FRAME) }
    }

    /// Removes the reference's echo from a 16 kHz mono mic block, in place (whole frames out; up to 9 ms
    /// waits for the next block).
    pub fn process(&mut self, block: &mut Vec<f32>) {
        self.pending.append(block);
        let whole = self.pending.len() / FRAME * FRAME;
        let (mut r, mut o, mut sink) = ([0.0f32; FRAME], [0.0f32; FRAME], [0.0f32; FRAME]);
        for m in self.pending[..whole].chunks_exact(FRAME) {
            next_frame(&mut r);
            if r.iter().map(|v| v * v).sum::<f32>() > 1e-5 * FRAME as f32 {
                HEARD.fetch_add(1, Ordering::Relaxed);
            }
            let ok = self.apm.process_render_f32(&[&r], &mut [&mut sink]).is_ok() && self.apm.process_capture_f32(&[m], &mut [&mut o]).is_ok();
            block.extend_from_slice(if ok { &o } else { m }); // a failed frame passes through unchanged
        }
        self.pending.drain(..whole);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The reference FIFO is process-wide: tests touching it take turns.
    static SERIAL: Mutex<()> = Mutex::new(());

    fn rms_db(x: &[f32]) -> f32 {
        10.0 * (x.iter().map(|v| v * v).sum::<f32>() / x.len().max(1) as f32 + 1e-12).log10()
    }

    /// Deterministic noise in -amp..amp (xorshift).
    fn noise(n: usize, amp: f32) -> Vec<f32> {
        let mut s = 0x2545_f491u32;
        (0..n)
            .map(|_| {
                s ^= s << 13;
                s ^= s >> 17;
                s ^= s << 5;
                (s as f32 / u32::MAX as f32 * 2.0 - 1.0) * amp
            })
            .collect()
    }

    #[test]
    fn cancels_a_delayed_echo() {
        let _g = SERIAL.lock().unwrap_or_else(|e| e.into_inner());
        REF.lock().unwrap().clear();
        let render = noise(16_000 * 4, 0.1);
        let delay = 640; // 40 ms
        let capture: Vec<f32> = (0..render.len()).map(|i| if i >= delay { render[i - delay] * 0.5 } else { 0.0 }).collect();
        let mut aec = Aec::new();
        let (mut out, mut inp) = (vec![], vec![]);
        for (r, c) in render.chunks(160).zip(capture.chunks(160)) {
            push_render(r);
            let mut b = c.to_vec();
            aec.process(&mut b);
            out.extend(b);
            inp.extend_from_slice(c);
        }
        let (a, b) = (rms_db(&inp[32_000..]), rms_db(&out[32_000..out.len()]));
        eprintln!("echo {a:.1} dB -> {b:.1} dB");
        assert!(out.len() + 160 > inp.len(), "output must keep pace ({} of {})", out.len(), inp.len());
        assert!(a - b >= 15.0, "echo must drop ≥ 15 dB ({a:.1} -> {b:.1})");
    }

    #[test]
    fn passes_the_mic_when_nothing_plays() {
        let _g = SERIAL.lock().unwrap_or_else(|e| e.into_inner());
        REF.lock().unwrap().clear();
        let tone: Vec<f32> = (0..32_000).map(|i| 0.1 * (std::f32::consts::TAU * 440.0 * i as f32 / 16_000.0).sin()).collect();
        let mut aec = Aec::new();
        let mut out = vec![];
        for c in tone.chunks(256) {
            let mut b = c.to_vec();
            aec.process(&mut b);
            out.extend(b);
        }
        let (a, b) = (rms_db(&tone[8_000..]), rms_db(&out[8_000..]));
        eprintln!("tone {a:.1} dB -> {b:.1} dB");
        assert!(out.len() + 160 > tone.len(), "output must keep pace");
        assert!((a - b).abs() <= 1.0, "speech with nothing playing must pass ({a:.1} -> {b:.1})");
    }

    /// Barge-in trusts the cancelled mic only after the canceller has heard the speaker: on the phone the first
    /// reply's first second still leaked (4918 → 2413 RMS) while later replies started at 16 dB.
    #[test]
    fn warms_up_after_3s_of_reference() {
        let _g = SERIAL.lock().unwrap_or_else(|e| e.into_inner());
        REF.lock().unwrap().clear();
        let mut aec = Aec::new();
        let feed = |aec: &mut Aec, secs: f32, amp: f32| {
            for r in noise((16_000.0 * secs) as usize, amp).chunks(160) {
                push_render(r);
                aec.process(&mut r.to_vec());
            }
        };
        feed(&mut aec, 5.0, 0.0);
        assert!(!warmed(), "silence on the speaker teaches the canceller nothing");
        feed(&mut aec, 2.0, 0.1);
        assert!(!warmed(), "2 s of reference is not enough");
        feed(&mut aec, 1.5, 0.1);
        assert!(warmed(), "3 s of reference is");
        let _fresh = Aec::new();
        assert!(!warmed(), "a new canceller starts over");
    }

    #[test]
    fn reference_is_capped() {
        let _g = SERIAL.lock().unwrap_or_else(|e| e.into_inner());
        REF.lock().unwrap().clear();
        push_render(&vec![0.1; 16_000 * 3]);
        let n = REF.lock().unwrap().len();
        REF.lock().unwrap().clear();
        assert!(n > 0 && n <= MAX_REF, "{n}");
    }
}
