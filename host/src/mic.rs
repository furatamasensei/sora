//! The laptop's own mic as a second ear, 16 kHz mono PCM in 100 ms chunks (any OS and device: see audio.rs).
use std::sync::mpsc::Receiver;

/// Opens the default mic; errs when the computer has none. An empty chunk now and then is the stream's keep-alive
/// probe, not audio.
pub fn spawn(notify: crate::Notify) -> Result<(Receiver<Vec<i16>>, String), String> {
    crate::audio::mic(protocol::MIC_RATE as usize / 10, notify)
}
