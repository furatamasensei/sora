//! Sound through the OS's own audio (cpal: ALSA/PulseAudio/PipeWire on Linux, WASAPI on Windows, CoreAudio on
//! macOS), at whatever rate and channel count the device runs: Sora's side is always 16 kHz mono in and 24 kHz
//! mono out, converted here.

/// Averages interleaved `channels` into one.
pub fn to_mono(frames: &[f32], channels: u16) -> Vec<f32> {
    let c = channels.max(1) as usize;
    frames.chunks_exact(c).map(|f| f.iter().sum::<f32>() / c as f32).collect()
}

/// Linear resampler that keeps its phase across calls (a stream arrives in pieces).
pub struct Resampler {
    step: f64,
    pos: f64,
    last: f32,
}

impl Resampler {
    pub fn new(from_hz: u32, to_hz: u32) -> Self {
        Self { step: from_hz as f64 / to_hz.max(1) as f64, pos: 0.0, last: 0.0 }
    }

    pub fn process(&mut self, input: &[f32]) -> Vec<f32> {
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
pub fn mic(chunk: usize, notify: crate::Notify) -> Result<std::sync::mpsc::Receiver<Vec<i16>>, String> {
    let (tx, rx) = channel::<Vec<i16>>();
    let (ready_tx, ready_rx) = channel::<Result<(), String>>();
    std::thread::spawn(move || {
        let open = || -> Result<cpal::Stream, String> {
            let d = cpal::default_host().default_input_device().ok_or("tidak ada mikrofon")?;
            let cfg = d.default_input_config().map_err(|e| format!("mikrofon tidak bisa dipakai: {e}"))?;
            let (rate, ch) = (cfg.sample_rate().0, cfg.channels());
            let mut rs = Resampler::new(rate, protocol::MIC_RATE);
            let mut acc: Vec<i16> = Vec::with_capacity(chunk);
            let tx: Sender<Vec<i16>> = tx.clone();
            let notify = notify.clone();
            let s = input_stream(&d, &cfg, move |x| {
                for v in rs.process(&to_mono(x, ch)) {
                    acc.push((v.clamp(-1.0, 1.0) * 32767.0) as i16);
                    if acc.len() == chunk {
                        let _ = tx.send(std::mem::replace(&mut acc, Vec::with_capacity(chunk)));
                        notify();
                    }
                }
            })?;
            s.play().map_err(|e| e.to_string())?;
            Ok(s)
        };
        match open() {
            Ok(stream) => {
                let _ = ready_tx.send(Ok(()));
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
    ready_rx.recv().map_err(|_| "mikrofon: thread berhenti".to_string())??;
    Ok(rx)
}

/// One sound being played: 24 kHz mono f32 queued here, pulled by the device at its own rate.
pub struct Output {
    queue: Mutex<VecDeque<f32>>,
    rate: u32,
    stop: AtomicBool,
    /// The device errored (a headset unplugged mid-reply): nothing will drain the queue any more.
    failed: Arc<AtomicBool>,
    resampler: Mutex<Resampler>,
}

impl Output {
    /// Opens the default speaker. Errs when there is none (the reply then stays text).
    pub fn open() -> Result<Arc<Output>, String> {
        let (tx, rx) = channel::<Result<Arc<Output>, String>>();
        std::thread::spawn(move || {
            let open = || -> Result<(cpal::Stream, Arc<Output>), String> {
                let d = cpal::default_host().default_output_device().ok_or("tidak ada speaker")?;
                let cfg = d.default_output_config().map_err(|e| format!("speaker tidak bisa dipakai: {e}"))?;
                let (rate, ch) = (cfg.sample_rate().0, cfg.channels() as usize);
                let failed = Arc::new(AtomicBool::new(false));
                let out = Arc::new(Output { queue: Mutex::new(VecDeque::new()), rate, stop: AtomicBool::new(false), failed: failed.clone(), resampler: Mutex::new(Resampler::new(24_000, rate)) });
                let o = out.clone();
                let next = move || o.queue.lock().unwrap().pop_front().unwrap_or(0.0);
                let err = move |e| {
                    eprintln!("speaker: {e}");
                    failed.store(true, Ordering::Relaxed);
                };
                let c: cpal::StreamConfig = cfg.config();
                let s = match cfg.sample_format() {
                    cpal::SampleFormat::F32 => d.build_output_stream(&c, move |x: &mut [f32], _: &_| x.chunks_mut(ch).for_each(|f| f.fill(next())), err, None),
                    cpal::SampleFormat::I16 => d.build_output_stream(&c, move |x: &mut [i16], _: &_| x.chunks_mut(ch).for_each(|f| f.fill((next() * 32767.0) as i16)), err, None),
                    cpal::SampleFormat::U16 => d.build_output_stream(&c, move |x: &mut [u16], _: &_| x.chunks_mut(ch).for_each(|f| f.fill((next() * 32767.0 + 32768.0) as u16)), err, None),
                    other => return Err(format!("format speaker {other} tidak didukung")),
                }
                .map_err(|e| e.to_string())?;
                s.play().map_err(|e| e.to_string())?;
                Ok((s, out))
            };
            match open() {
                Ok((stream, out)) => {
                    let _ = tx.send(Ok(out.clone()));
                    while !out.stop.load(Ordering::Relaxed) && !out.failed.load(Ordering::Relaxed) {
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

    /// Cuts the sound now and closes the device.
    pub fn close(&self) {
        self.queue.lock().unwrap().clear();
        self.stop.store(true, Ordering::Relaxed);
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

    #[test]
    fn to_mono_averages() {
        assert_eq!(to_mono(&[1.0, 0.0, 0.0, 1.0], 2), [0.5, 0.5]);
        assert_eq!(to_mono(&[0.3, 0.6], 1), [0.3, 0.6]);
    }
}
