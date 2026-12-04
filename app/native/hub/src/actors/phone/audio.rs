//! The phone's mic and speaker over AAudio (echo-cancelled), reply levels and playback.
use crate::actors::barge::{mix, Queue};
use ndk::audio::{AudioCallbackResult, AudioDirection, AudioFormat, AudioStream, AudioStreamBuilder};
use std::ffi::c_void;
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::mpsc::{channel, Receiver, RecvTimeoutError};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use sora_core::resample::Resampler;
use sora_core::{Sink, Speaker};
use super::{PLAY_GEN, SPEAK_LEVEL};
use super::view::{log};

/// Replies, the chime and the onboarding clips are all 24 kHz mono PCM16.
const OUT_RATE: u32 = 24_000;

/// The phone's mic, echo-cancelled in AAudio's own callback: the canceller then takes mic and reference in
/// real time, whatever the brain thread is doing (pulled from that thread, every pause in reading — STT, the
/// voice check, a drain — shifted the mic against the reference and the reply's start leaked: measured
/// 3652 → 1682 RMS, over the VAD's 1200, so Sora cut itself off).
pub struct Mic {
    _stream: AudioStream,
    rx: Receiver<Vec<i16>>,
    /// Cancelled samples received but not handed out yet.
    held: Vec<i16>,
}

impl Mic {
    pub fn open() -> Result<Self, String> {
        let (tx, rx) = channel::<Vec<i16>>();
        let mut aec = sora_core::aec::Aec::new();
        let mut cb = move |_: &AudioStream, data: *const c_void, frames: i32| {
            // SAFETY: AAudio hands `frames` mono i16 frames (the format requested below).
            let b = unsafe { std::slice::from_raw_parts(data.cast::<i16>(), frames.max(0) as usize) };
            let mut x: Vec<f32> = b.iter().map(|&v| v as f32 / 32768.0).collect();
            aec.process(&mut x); // whole 10 ms frames; the rest waits for the next callback
            let _ = tx.send(x.iter().map(|v| (v.clamp(-1.0, 1.0) * 32767.0) as i16).collect());
            AudioCallbackResult::Continue
        };
        // AAudio's default input preset is already VOICE_RECOGNITION.
        let s = AudioStreamBuilder::new()
            .map_err(|e| format!("AAudio: {e}"))?
            .direction(AudioDirection::Input)
            .sample_rate(sora_core::pcm::MIC_RATE as i32)
            .channel_count(1)
            .format(AudioFormat::PCM_I16)
            .data_callback(Box::new(move |s, d, n| cb(s, d as *const c_void, n)))
            .open_stream()
            .map_err(|e| format!("mic HP: AAudio buka: {e} (izin mikrofon?)"))?;
        s.request_start().map_err(|e| format!("mic HP: AAudio mulai: {e}"))?;
        Ok(Self { _stream: s, rx, held: Vec::new() })
    }

    /// Blocks until `n` samples (or what came within 1 s) arrived.
    pub fn read(&mut self, n: usize) -> Result<Vec<i16>, String> {
        let until = std::time::Instant::now() + std::time::Duration::from_secs(1);
        while self.held.len() < n {
            match self.rx.recv_timeout(until.saturating_duration_since(std::time::Instant::now())) {
                Ok(c) => self.held.extend(c),
                Err(RecvTimeoutError::Timeout) => break,
                Err(RecvTimeoutError::Disconnected) => return Err("mic HP: stream berhenti".into()),
            }
        }
        let k = n.min(self.held.len());
        Ok(self.held.drain(..k).collect())
    }

    /// Throws away what was buffered (our own reply, speech heard while busy).
    pub fn drain(&mut self) {
        while self.rx.try_recv().is_ok() {}
        self.held.clear();
    }
}

/// The phone's one speaker stream, open from the first sound on (on its own thread: an AAudio stream can't
/// move between threads). Every sound is mixed into it, so the echo reference's delay stays fixed: a stream
/// per sound made the canceller start over each time (measured on the laptop, #14).
struct Device {
    outs: Arc<Mutex<Vec<Arc<Queue>>>>,
    failed: Arc<AtomicBool>,
}

static DEVICE: Mutex<Option<Device>> = Mutex::new(None);

/// The open stream's sounds, opening the stream when there is none yet (or the last one errored).
fn device() -> Result<Arc<Mutex<Vec<Arc<Queue>>>>, String> {
    let mut g = DEVICE.lock().map_err(|e| e.to_string())?;
    if let Some(d) = g.as_ref().filter(|d| !d.failed.load(Ordering::Relaxed)) {
        return Ok(d.outs.clone());
    }
    let (outs, failed) = (Arc::new(Mutex::new(Vec::<Arc<Queue>>::new())), Arc::new(AtomicBool::new(false)));
    let (tx, rx) = channel::<Result<(), String>>();
    let (o, f, f2, idle_outs) = (outs.clone(), failed.clone(), failed.clone(), outs.clone());
    std::thread::spawn(move || {
        let mut to_ref = Resampler::new(OUT_RATE, sora_core::pcm::MIC_RATE);
        let cb = move |_: &AudioStream, data: *mut c_void, frames: i32| {
            let m = mix(&mut o.lock().unwrap_or_else(|e| e.into_inner()), frames.max(0) as usize);
            // SAFETY: AAudio hands a buffer of `frames` mono i16 frames (the format requested below).
            unsafe { std::ptr::copy_nonoverlapping(m.as_ptr(), data.cast::<i16>(), m.len()) };
            let x: Vec<f32> = m.iter().map(|&v| v as f32 / 32768.0).collect();
            sora_core::aec::push_render(&to_ref.process(&x));
            set_speak_level(level(&m));
            AudioCallbackResult::Continue
        };
        let open = || -> Result<AudioStream, String> {
            let s = AudioStreamBuilder::new()
                .map_err(|e| format!("AAudio: {e}"))?
                .direction(AudioDirection::Output)
                .sample_rate(OUT_RATE as i32)
                .channel_count(1)
                .format(AudioFormat::PCM_I16)
                .data_callback(Box::new(cb))
                .error_callback(Box::new(move |_, e| {
                    log(format!("speaker HP: {e}"));
                    f2.store(true, Ordering::Relaxed);
                }))
                .open_stream()
                .map_err(|e| format!("AAudio buka: {e}"))?;
            s.request_start().map_err(|e| format!("AAudio mulai: {e}"))?;
            Ok(s)
        };
        match open() {
            Ok(stream) => {
                let _ = tx.send(Ok(()));
                // An open stream plays silence all along and keeps the audio server busy (measured ~20 % CPU across
                // audioserver and the HAL): closed after 30 s with nothing to play outside voice mode. In voice mode it
                // stays, so the echo canceller keeps its delay between replies; the next sound reopens it.
                let mut idle = 0u32;
                while !f.load(Ordering::Relaxed) {
                    std::thread::sleep(std::time::Duration::from_millis(50));
                    let quiet = idle_outs.lock().unwrap_or_else(|e| e.into_inner()).is_empty() && !super::VOICE.load(Ordering::SeqCst);
                    idle = if quiet { idle + 1 } else { 0 };
                    if idle >= 600 {
                        f.store(true, Ordering::Relaxed);
                    }
                }
                drop(stream);
            }
            Err(e) => {
                let _ = tx.send(Err(e));
            }
        }
    });
    rx.recv().map_err(|_| "speaker HP: thread berhenti".to_string())??;
    *g = Some(Device { outs: outs.clone(), failed });
    Ok(outs)
}

pub struct Out;

/// The last sound opened, and the bytes written to it (see `played`).
static LAST: Mutex<Option<(Arc<Queue>, Arc<AtomicUsize>)>> = Mutex::new(None);

/// Bytes of the last opened sound the speaker has played: written minus still queued.
pub(super) fn played() -> usize {
    LAST.lock().unwrap_or_else(|e| e.into_inner()).as_ref().map_or(0, |(q, w)| {
        w.load(Ordering::Relaxed).saturating_sub(q.q.lock().unwrap_or_else(|e| e.into_inner()).len() * 2)
    })
}

impl Speaker for Out {
    fn open(&self) -> Result<Box<dyn Sink>, String> {
        let (q, w) = (Arc::new(Queue::default()), Arc::new(AtomicUsize::new(0)));
        device()?.lock().map_err(|e| e.to_string())?.push(q.clone());
        *LAST.lock().unwrap_or_else(|e| e.into_inner()) = Some((q.clone(), w.clone()));
        Ok(Box::new(OutSink(q, w)))
    }
}

/// One sound on the speaker stream; dropped (finished or cancelled) it leaves the mix.
struct OutSink(Arc<Queue>, Arc<AtomicUsize>);

impl Sink for OutSink {
    fn write(&mut self, pcm: &[u8]) -> bool {
        self.0.q.lock().unwrap_or_else(|e| e.into_inner()).extend(pcm.chunks_exact(2).map(|c| i16::from_le_bytes([c[0], c[1]])));
        self.1.fetch_add(pcm.len() / 2 * 2, Ordering::Relaxed);
        true
    }

    fn finish(self: Box<Self>, cancel: &dyn Fn() -> bool) {
        // the stream keeps playing what is queued; keep checking so an interruption still cuts it short
        while !self.0.q.lock().unwrap_or_else(|e| e.into_inner()).is_empty() && !cancel() {
            std::thread::sleep(std::time::Duration::from_millis(30));
        }
    }
}

impl Drop for OutSink {
    fn drop(&mut self) {
        self.0.close();
    }
}

/// Loudness on the desktop meter's log scale (0..1).
pub(super) fn level(s: &[i16]) -> f32 {
    let rms = (s.iter().map(|&v| (v as f32).powi(2)).sum::<f32>() / s.len().max(1) as f32).sqrt();
    ((rms.max(1.0).log10() - 1.5) / 3.0).clamp(0.0, 1.0)
}

pub(super) fn set_speak_level(l: f32) {
    if let Ok(mut g) = SPEAK_LEVEL.lock() {
        *g = (l, Some(Instant::now()));
    }
}

pub(super) fn speak_level() -> f32 {
    SPEAK_LEVEL.lock().ok().filter(|g| g.1.is_some_and(|t| t.elapsed() < Duration::from_millis(250))).map_or(0.0, |g| g.0)
}


/// Plays a prerecorded clip until a newer `PhonePlay` arrives (the orb follows the speaker stream's level).
pub(super) fn play(pcm: &[u8], id: u32) {
    let current = || PLAY_GEN.load(Ordering::SeqCst) == id;
    let Ok(mut s) = sora_core::Speaker::open(&Out) else { return };
    for c in pcm.chunks(4_800) {
        if !current() || !s.write(c) {
            break;
        }
    }
    s.finish(&|| !current());
}

/// Two rising beeps when the wake word is recognised.
pub(super) fn chime(out: &Out) {
    let Ok(mut s) = sora_core::Speaker::open(out) else { return };
    let tone = |hz: f32, ms: usize| {
        let n = 24 * ms;
        (0..n).flat_map(move |i| {
            let fade = (i.min(n - i) as f32 / 240.0).min(1.0);
            (((i as f32 * hz * std::f32::consts::TAU / 24_000.0).sin() * 9000.0 * fade) as i16).to_le_bytes()
        })
    };
    let pcm: Vec<u8> = tone(880.0, 90).chain(tone(1320.0, 120)).collect();
    s.write(&pcm);
    s.finish(&|| false);
}

