//! Sound through the OS's own audio (cpal: ALSA/PulseAudio/PipeWire on Linux, WASAPI on Windows, CoreAudio on
//! macOS), at whatever rate and channel count the device runs: Sora's side is always 16 kHz mono in and 24 kHz
//! mono out, converted here.

/// Averages interleaved `channels` into one.
pub fn to_mono(frames: &[f32], channels: u16) -> Vec<f32> {
    let c = channels.max(1) as usize;
    frames.chunks_exact(c).map(|f| f.iter().sum::<f32>() / c as f32).collect()
}

/// Automatic level control right after capture: OS mic gain varies (a hot mic drives RMS near full scale and the
/// voice gate rejects real speech as noise), so every consumer downstream gets one consistent level instead.
/// The room is not normalized: only blocks clearly above the noise floor get a boost past 1, so hiss stays put.
pub struct Agc {
    /// Smoothed input RMS (~100 ms), tracked before the gain so the loop cannot feed back on itself.
    rms: f32,
    /// Slow minimum of the block RMS: the room, not the voice. Unset (≤ 0) until the first audible block.
    floor: f32,
    gain: f32,
}

impl Agc {
    /// Target RMS in f32 full scale (~1800 of 32768).
    const TARGET: f32 = 0.055;
    const MIN_GAIN: f32 = 0.3;
    const MAX_GAIN: f32 = 4.0;
    /// A block this far above the floor is a voice: the only case where the gain may go past 1.
    const VOICE_OVER_FLOOR: f32 = 3.0;
    const RMS_TAU: f32 = 0.1;
    const FLOOR_TAU: f32 = 2.0;
    /// The floor follows the room only while the block is within this of it; anything clearer is a voice.
    const FLOOR_HOLD: f32 = 1.5;
    const ATTACK_TAU: f32 = 0.02;
    const RELEASE_TAU: f32 = 0.5;

    pub fn new() -> Self {
        Self { rms: 0.0, floor: 0.0, gain: 1.0 }
    }

    /// Levels a block of 16 kHz audio in place, then soft-limits it so peaks stay under full scale.
    pub fn process(&mut self, block: &mut [f32]) {
        if block.is_empty() {
            return;
        }
        let dt = block.len() as f32 / protocol::MIC_RATE as f32;
        let block_rms = (block.iter().map(|v| v * v).sum::<f32>() / block.len() as f32).sqrt();
        self.rms = pole(self.rms, block_rms, dt / Self::RMS_TAU);
        if self.floor <= 0.0 || block_rms < self.floor {
            // falls at once to a quieter block: that is the room
            self.floor = block_rms;
        } else if block_rms <= Self::FLOOR_HOLD * self.floor {
            // the room got louder: follow it slowly, but stop at the first clear rise, which is a voice
            self.floor = pole(self.floor, block_rms, dt / Self::FLOOR_TAU);
        }
        let voice = self.rms >= Self::VOICE_OVER_FLOOR * self.floor;
        // cutting a hot signal is always allowed; boosting only what the room cannot explain
        let wanted = if self.rms > 0.0 {
            (Self::TARGET / self.rms).clamp(Self::MIN_GAIN, if voice { Self::MAX_GAIN } else { 1.0 })
        } else {
            1.0
        };
        // fast attack when cutting a hot signal, slow release when boosting: no pumping
        let tau = if wanted < self.gain { Self::ATTACK_TAU } else { Self::RELEASE_TAU };
        self.gain = pole(self.gain, wanted, dt / tau);
        for v in block.iter_mut() {
            *v = (*v * self.gain).tanh();
        }
    }
}

/// One-pole smoothing: moves `v` toward `to`, `steps` being the elapsed time in time constants.
fn pole(v: f32, to: f32, steps: f32) -> f32 {
    to + (v - to) * (-steps).exp()
}

/// Linear resampler that keeps its phase across calls (a stream arrives in pieces). Downsampling low-passes first
/// (windowed sinc): what lies above the new Nyquist would otherwise fold back as audible noise (measured in the test).
pub struct Resampler {
    step: f64,
    pos: f64,
    last: f32,
    taps: Vec<f32>,
    /// The input's last `taps.len() - 1` samples, so the filter runs across piece seams.
    hist: Vec<f32>,
}

impl Resampler {
    pub fn new(from_hz: u32, to_hz: u32) -> Self {
        let step = from_hz as f64 / to_hz.max(1) as f64;
        let taps = if step > 1.0 { lowpass(0.45 / step, 63) } else { Vec::new() };
        let hist = vec![0.0; taps.len().saturating_sub(1)];
        Self { step, pos: 0.0, last: 0.0, taps, hist }
    }

    pub fn process(&mut self, input: &[f32]) -> Vec<f32> {
        let filtered;
        let input = if self.taps.is_empty() {
            input
        } else {
            let n = self.hist.len();
            self.hist.extend_from_slice(input);
            filtered = (0..input.len()).map(|i| self.taps.iter().zip(&self.hist[i..=i + n]).map(|(t, x)| t * x).sum()).collect::<Vec<f32>>();
            self.hist.drain(..input.len());
            &filtered[..]
        };
        let mut out = Vec::with_capacity((input.len() as f64 / self.step) as usize + 1);
        // sample i of this piece; -1 is the previous piece's last
        let at = |i: isize| if i < 0 { self.last } else { input[i as usize] };
        // position p (in this piece's samples) interpolates between samples floor(p)-1 and floor(p): one sample of
        // delay, so the previous piece's last sample bridges the seam
        while self.pos < input.len() as f64 {
            let i = self.pos.floor() as isize - 1;
            let t = (self.pos - self.pos.floor()) as f32;
            let (a, b) = (at(i), at(i + 1));
            out.push(a + (b - a) * t);
            self.pos += self.step;
        }
        self.pos -= input.len() as f64;
        if let Some(&l) = input.last() {
            self.last = l;
        }
        out
    }
}

/// Blackman-windowed sinc low-pass, `cutoff` in cycles per sample, unity gain at DC.
fn lowpass(cutoff: f64, n: usize) -> Vec<f32> {
    let m = (n - 1) as f64;
    let h: Vec<f64> = (0..n)
        .map(|i| {
            let x = i as f64 - m / 2.0;
            let sinc = if x == 0.0 { 2.0 * cutoff } else { (2.0 * std::f64::consts::PI * cutoff * x).sin() / (std::f64::consts::PI * x) };
            let a = 2.0 * std::f64::consts::PI * i as f64 / m;
            sinc * (0.42 - 0.5 * a.cos() + 0.08 * (2.0 * a).cos())
        })
        .collect();
    let sum: f64 = h.iter().sum();
    h.iter().map(|v| (v / sum) as f32).collect()
}

use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use std::collections::VecDeque;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{Sender, channel};
use std::sync::{Arc, Mutex};

/// Builds an input stream in whatever sample format the device has, handing f32 frames to `f`.
fn input_stream(d: &cpal::Device, cfg: &cpal::SupportedStreamConfig, mut f: impl FnMut(&[f32]) + Send + 'static) -> Result<cpal::Stream, String> {
    let err = |e| eprintln!("mic: {e}");
    let c: cpal::StreamConfig = cfg.config();
    let r = match cfg.sample_format() {
        cpal::SampleFormat::F32 => d.build_input_stream(&c, move |x: &[f32], _: &_| f(x), err, None),
        cpal::SampleFormat::I16 => d.build_input_stream(&c, move |x: &[i16], _: &_| f(&x.iter().map(|&v| v as f32 / 32768.0).collect::<Vec<_>>()), err, None),
        cpal::SampleFormat::U16 => d.build_input_stream(&c, move |x: &[u16], _: &_| f(&x.iter().map(|&v| (v as f32 - 32768.0) / 32768.0).collect::<Vec<_>>()), err, None),
        other => return Err(format!("format mikrofon {other} tidak didukung")),
    };
    r.map_err(|e| e.to_string())
}

/// The default mic as 16 kHz mono i16, `chunk` samples per send. The stream lives on its own thread (cpal streams
/// can't move between threads on every OS) until the receiver is dropped.
pub fn mic(chunk: usize, notify: crate::Notify) -> Result<(std::sync::mpsc::Receiver<Vec<i16>>, String), String> {
    let (tx, rx) = channel::<Vec<i16>>();
    let (ready_tx, ready_rx) = channel::<Result<String, String>>();
    std::thread::spawn(move || {
        let open = || -> Result<(cpal::Stream, String), String> {
            let d = cpal::default_host().default_input_device().ok_or("tidak ada mikrofon")?;
            let cfg = d.default_input_config().map_err(|e| format!("mikrofon tidak bisa dipakai: {e}"))?;
            let (rate, ch) = (cfg.sample_rate().0, cfg.channels());
            let desc = format!("{} @ {rate} Hz {ch}ch", d.name().unwrap_or_else(|_| "tanpa nama".into()));
            let mut rs = Resampler::new(rate, protocol::MIC_RATE);
            let mut agc = Agc::new();
            let mut aec = crate::aec::Aec::new();
            let mut acc: Vec<i16> = Vec::with_capacity(chunk);
            let tx: Sender<Vec<i16>> = tx.clone();
            let notify = notify.clone();
            let s = input_stream(&d, &cfg, move |x| {
                let mut block = rs.process(&to_mono(x, ch));
                aec.process(&mut block); // before the AGC: the canceller needs the echo's level as it was played
                agc.process(&mut block);
                for v in block {
                    acc.push((v.clamp(-1.0, 1.0) * 32767.0) as i16);
                    if acc.len() == chunk {
                        let _ = tx.send(std::mem::replace(&mut acc, Vec::with_capacity(chunk)));
                        notify();
                    }
                }
            })?;
            s.play().map_err(|e| e.to_string())?;
            Ok((s, desc))
        };
        match open() {
            Ok((stream, desc)) => {
                let _ = ready_tx.send(Ok(desc));
                // a send fails once the hub dropped the receiver: probe with an empty chunk now and then
                while tx.send(Vec::new()).is_ok() {
                    std::thread::sleep(std::time::Duration::from_secs(1));
                }
                drop(stream);
            }
            Err(e) => {
                let _ = ready_tx.send(Err(e));
            }
        }
    });
    let desc = ready_rx.recv().map_err(|_| "mikrofon: thread berhenti".to_string())??;
    Ok((rx, desc))
}

/// One sound being played: 24 kHz mono PCM resampled to the device rate and queued here, mixed into the one
/// speaker stream (`Device`) at the device's own pace.
pub struct Output {
    queue: Mutex<VecDeque<f32>>,
    rate: u32,
    closed: AtomicBool,
    /// The device errored (a headset unplugged mid-reply): nothing will drain the queue any more.
    failed: Arc<AtomicBool>,
    resampler: Mutex<Resampler>,
}

/// The app's single speaker stream, open from the first sound on. One continuous stream keeps the echo
/// reference's delay fixed: a stream per sound shifted it each time and the canceller had to start over
/// (measured: 3.8 dB in a new stream's first second vs 28 dB on one kept open).
// shortcut: stays on the device that was default when it opened (reopened only after a device error); follow
// default-device changes if users switch outputs mid-session.
struct Device {
    outs: Mutex<Vec<Arc<Output>>>,
    rate: u32,
    failed: Arc<AtomicBool>,
}

static DEVICE: Mutex<Option<Arc<Device>>> = Mutex::new(None);

/// The next `frames` samples of every open output added up; closed outputs leave the list.
fn mix(outs: &mut Vec<Arc<Output>>, frames: usize) -> Vec<f32> {
    outs.retain(|o| !o.closed.load(Ordering::Relaxed));
    let mut m = vec![0.0f32; frames];
    for o in outs.iter() {
        let mut q = o.queue.lock().unwrap();
        let n = q.len().min(frames);
        m.iter_mut().zip(q.drain(..n)).for_each(|(d, s)| *d += s);
    }
    m
}

impl Device {
    /// The open speaker stream, opening the default device when there is none yet (or the last one errored).
    fn get() -> Result<Arc<Device>, String> {
        let mut g = DEVICE.lock().unwrap();
        if let Some(d) = g.as_ref().filter(|d| !d.failed.load(Ordering::Relaxed)) {
            return Ok(d.clone());
        }
        let d = Self::open()?;
        *g = Some(d.clone());
        Ok(d)
    }

    fn open() -> Result<Arc<Device>, String> {
        let (tx, rx) = channel::<Result<Arc<Device>, String>>();
        std::thread::spawn(move || {
            let open = || -> Result<(cpal::Stream, Arc<Device>), String> {
                let d = cpal::default_host().default_output_device().ok_or("tidak ada speaker")?;
                let cfg = d.default_output_config().map_err(|e| format!("speaker tidak bisa dipakai: {e}"))?;
                let (rate, ch) = (cfg.sample_rate().0, cfg.channels() as usize);
                let failed = Arc::new(AtomicBool::new(false));
                let dev = Arc::new(Device { outs: Mutex::new(Vec::new()), rate, failed: failed.clone() });
                let o = dev.clone();
                // what the device is handed is the echo reference for the mic (`aec`)
                let mut to_ref = Resampler::new(rate, protocol::MIC_RATE);
                let mut play = move |frames: usize| -> Vec<f32> {
                    let v = mix(&mut o.outs.lock().unwrap(), frames);
                    crate::aec::push_render(&to_ref.process(&v));
                    v
                };
                let err = move |e| {
                    eprintln!("speaker: {e}");
                    failed.store(true, Ordering::Relaxed);
                };
                let c: cpal::StreamConfig = cfg.config();
                let s = match cfg.sample_format() {
                    cpal::SampleFormat::F32 => d.build_output_stream(&c, move |x: &mut [f32], _: &_| {
                        let v = play(x.len() / ch);
                        x.chunks_mut(ch).zip(v).for_each(|(f, s)| f.fill(s))
                    }, err, None),
                    cpal::SampleFormat::I16 => d.build_output_stream(&c, move |x: &mut [i16], _: &_| {
                        let v = play(x.len() / ch);
                        x.chunks_mut(ch).zip(v).for_each(|(f, s)| f.fill((s * 32767.0) as i16))
                    }, err, None),
                    cpal::SampleFormat::U16 => d.build_output_stream(&c, move |x: &mut [u16], _: &_| {
                        let v = play(x.len() / ch);
                        x.chunks_mut(ch).zip(v).for_each(|(f, s)| f.fill((s * 32767.0 + 32768.0) as u16))
                    }, err, None),
                    other => return Err(format!("format speaker {other} tidak didukung")),
                }
                .map_err(|e| e.to_string())?;
                s.play().map_err(|e| e.to_string())?;
                Ok((s, dev))
            };
            match open() {
                Ok((stream, dev)) => {
                    let _ = tx.send(Ok(dev.clone()));
                    while !dev.failed.load(Ordering::Relaxed) {
                        std::thread::sleep(std::time::Duration::from_millis(20));
                    }
                    drop(stream);
                }
                Err(e) => {
                    let _ = tx.send(Err(e));
                }
            }
        });
        rx.recv().map_err(|_| "speaker: thread berhenti".to_string())?
    }
}

impl Output {
    fn new(rate: u32, failed: Arc<AtomicBool>) -> Arc<Output> {
        Arc::new(Output { queue: Mutex::new(VecDeque::new()), rate, closed: AtomicBool::new(false), failed, resampler: Mutex::new(Resampler::new(24_000, rate)) })
    }

    /// A new sound on the speaker stream. Errs when there is no speaker (the reply then stays text).
    pub fn open() -> Result<Arc<Output>, String> {
        let d = Device::get()?;
        let o = Output::new(d.rate, d.failed.clone());
        d.outs.lock().unwrap().push(o.clone());
        Ok(o)
    }


    /// Queues 24 kHz mono PCM16.
    pub fn write(&self, pcm: &[u8]) {
        let x: Vec<f32> = pcm.chunks_exact(2).map(|c| i16::from_le_bytes([c[0], c[1]]) as f32 / 32768.0).collect();
        let y = self.resampler.lock().unwrap().process(&x);
        self.queue.lock().unwrap().extend(y);
    }

    /// Still has sound queued that the device will play (false once the device errored).
    pub fn playing(&self) -> bool {
        !self.failed.load(Ordering::Relaxed) && !self.queue.lock().unwrap().is_empty()
    }

    /// Cuts the sound now and leaves the mix (the device stream stays open for the next sound).
    pub fn close(&self) {
        self.queue.lock().unwrap().clear();
        self.closed.store(true, Ordering::Relaxed);
    }

    /// Queued sound in seconds.
    pub fn queued_secs(&self) -> f32 {
        self.queue.lock().unwrap().len() as f32 / self.rate as f32
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn resample_48k_to_16k_keeps_length_ratio() {
        let mut r = Resampler::new(48_000, 16_000);
        let n: usize = (0..10).map(|_| r.process(&[0.1; 480]).len()).sum();
        assert!((1599..=1601).contains(&n), "{n}");
    }

    #[test]
    fn resample_16k_to_48k_triples() {
        let mut r = Resampler::new(24_000, 48_000);
        let n: usize = (0..10).map(|_| r.process(&[0.1; 240]).len()).sum();
        assert!((4799..=4801).contains(&n), "{n}");
    }

    #[test]
    fn resample_keeps_dc() {
        let mut r = Resampler::new(44_100, 16_000);
        r.process(&[0.5; 441]);
        assert!(r.process(&[0.5; 441]).iter().all(|&v| (v - 0.5).abs() < 1e-6));
    }

    /// RMS of a `hz` tone at 48 kHz after resampling to 16 kHz (the first 100 ms skipped: filter warm-up).
    fn rms_after(hz: f32) -> f32 {
        let mut r = Resampler::new(48_000, 16_000);
        let x: Vec<f32> = (0..48_000).map(|i| (2.0 * std::f32::consts::PI * hz * i as f32 / 48_000.0).sin()).collect();
        let y: Vec<f32> = x.chunks(480).flat_map(|c| r.process(c)).skip(1600).collect();
        (y.iter().map(|v| v * v).sum::<f32>() / y.len() as f32).sqrt()
    }

    #[test]
    fn downsampling_blocks_what_would_alias() {
        // above 8 kHz can't exist at 16 kHz: unfiltered, a 12 kHz tone folds back to an audible 4 kHz
        let (speech, alias) = (rms_after(1_000.0), rms_after(12_000.0));
        eprintln!("1 kHz {speech:.3}, 12 kHz {alias:.4}");
        assert!(speech > 0.65, "speech band must pass ({speech})");
        assert!(alias < 0.707 * 0.03, "12 kHz must be ≥30 dB down ({alias})");
    }

    /// One device stream plays every open `Output`: their sound adds up, and a closed one leaves the mix.
    #[test]
    fn mix_sums_open_outputs_and_drops_closed() {
        let failed = Arc::new(AtomicBool::new(false));
        let (a, b) = (Output::new(24_000, failed.clone()), Output::new(24_000, failed));
        a.queue.lock().unwrap().extend([0.1, 0.1, 0.1]);
        b.queue.lock().unwrap().extend([0.2]);
        let mut outs = vec![a.clone(), b.clone()];
        let m = mix(&mut outs, 4);
        assert!(m.iter().zip([0.3, 0.1, 0.1, 0.0]).all(|(x, y)| (x - y).abs() < 1e-6), "{m:?}");
        a.close();
        mix(&mut outs, 1);
        assert_eq!(outs.len(), 1, "a closed output must leave the mix");
    }

    #[test]
    fn to_mono_averages() {
        assert_eq!(to_mono(&[1.0, 0.0, 0.0, 1.0], 2), [0.5, 0.5]);
        assert_eq!(to_mono(&[0.3, 0.6], 1), [0.3, 0.6]);
    }

    fn rms(x: &[f32]) -> f32 {
        (x.iter().map(|v| v * v).sum::<f32>() / x.len() as f32).sqrt()
    }

    /// Runs `secs` of a 440 Hz tone at `amp` through `agc` in 256-sample blocks.
    fn agc_tone_with(agc: &mut Agc, amp: f32, secs: f32) -> Vec<f32> {
        let n = (protocol::MIC_RATE as f32 * secs) as usize;
        (0..n)
            .step_by(256)
            .flat_map(|i| {
                let mut b: Vec<f32> = (i..(i + 256).min(n))
                    .map(|i| amp * (2.0 * std::f32::consts::PI * 440.0 * i as f32 / protocol::MIC_RATE as f32).sin())
                    .collect();
                agc.process(&mut b);
                b
            })
            .collect()
    }

    fn agc_tone(amp: f32, secs: f32) -> Vec<f32> {
        agc_tone_with(&mut Agc::new(), amp, secs)
    }

    /// A quiet voice (4× the floor) is lifted toward the target.
    #[test]
    fn agc_boosts_a_voice_above_the_floor() {
        let mut agc = Agc::new();
        agc_tone_with(&mut agc, 0.0057, 2.0); // the room: RMS ≈ 0.004
        let voice = 0.024; // RMS ≈ 0.017, ~4× the floor
        let out = agc_tone_with(&mut agc, voice, 2.0);
        let (before, after) = (voice / 2f32.sqrt(), rms(&out[protocol::MIC_RATE as usize..])); // first second: settling
        eprintln!("voice: rms {before:.4} -> {after:.4}");
        assert!(after > 2.5 * before, "voice above the floor must be amplified ({before:.4} -> {after:.4})");
        assert!((0.04..=0.07).contains(&after), "voice must land near the 0.055 target ({after:.4})");
    }

    /// Steady room noise is the floor: never boosted, whatever its level.
    #[test]
    fn agc_leaves_steady_noise_alone() {
        let noise = 0.0113; // RMS ≈ 0.008, a hissy room well under the target
        let out = agc_tone(noise, 3.0);
        let before = noise / 2f32.sqrt();
        let after = rms(&out[protocol::MIC_RATE as usize..]);
        eprintln!("steady noise: rms {before:.4} -> {after:.4}");
        assert!(after <= 1.05 * before, "noise must not be normalized ({before:.4} -> {after:.4})");
    }

    #[test]
    fn agc_attenuates_a_hot_tone_without_clipping() {
        let hot = 0.9;
        let out = agc_tone(hot, 1.0);
        let (before, after) = (hot / 2f32.sqrt(), rms(&out[protocol::MIC_RATE as usize / 2..]));
        eprintln!("hot tone: rms {before:.4} -> {after:.4}, peak {:.4}", out.iter().fold(0.0f32, |m, v| m.max(v.abs())));
        assert!(out.iter().all(|v| v.abs() < 1.0), "hot tone must never hit full scale");
        assert!(after < 0.5 * before, "hot tone must be attenuated ({before:.4} -> {after:.4})");
    }

    #[test]
    fn agc_leaves_silence_alone() {
        let mut agc = Agc::new();
        let mut block = vec![0.0; 8000];
        agc.process(&mut block);
        assert!(block.iter().all(|&v| v == 0.0), "digital silence must stay silent");
    }
}
