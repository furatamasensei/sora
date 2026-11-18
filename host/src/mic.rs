//! The laptop's own mic as a second ear, 16 kHz mono PCM through `arecord` (like `aplay` for output).
use std::io::Read;
use std::sync::mpsc::{channel, Receiver};

// shortcut: Linux/ALSA only, like the `aplay` output; use cpal once the hub runs on macOS/Windows.
pub fn spawn(notify: crate::Notify) -> Result<Receiver<Vec<i16>>, String> {
    let rate = protocol::MIC_RATE.to_string();
    let mut child = std::process::Command::new("arecord")
        .args(["-q", "-t", "raw", "-f", "S16_LE", "-c", "1", "-r", &rate])
        .stdout(std::process::Stdio::piped())
        .stderr(std::process::Stdio::null())
        .spawn()
        .map_err(|e| format!("arecord: {e}"))?;
    let mut out = child.stdout.take().ok_or("arecord: tanpa stdout")?;
    let (tx, rx) = channel();
    std::thread::spawn(move || {
        let mut buf = [0u8; protocol::MIC_RATE as usize / 10 * 2]; // 100 ms
        while out.read_exact(&mut buf).is_ok() {
            if tx.send(buf.chunks_exact(2).map(|c| i16::from_le_bytes([c[0], c[1]])).collect()).is_err() {
                break; // hub gone
            }
            notify();
        }
        let _ = child.kill();
        let _ = child.wait();
    });
    Ok(rx)
}
