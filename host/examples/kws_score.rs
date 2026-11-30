//! Max openWakeWord score of a WAV, without a mic (acceptance test for a trained classifier):
//! `WAKE_DIR=~/.local/share/sora/wake cargo run -p sora-host --example kws_score -- clip.wav`
//! The WAV must be 16 kHz mono PCM16; `hai_sora.onnx` (or a swapped-in model of the same name) is
//! expected beside `melspectrogram.onnx` and `embedding_model.onnx` in `$WAKE_DIR`.
use sora_host::wake::{FRAME, SR, THRESHOLD, WakeDetector, read_wav};

fn main() {
    let path = std::env::args().nth(1).expect("usage: kws_score <wav>");
    let (rate, pcm) = read_wav(path.as_ref()).unwrap_or_else(|e| panic!("{path}: {e}"));
    if rate as usize != SR {
        panic!("{path}: {rate} Hz — butuh 16 kHz mono");
    }
    let mut d = WakeDetector::load().unwrap_or_else(|e| panic!("model: {e}"));
    let mut max = 0.0f32;
    for chunk in pcm.chunks(FRAME) {
        d.push(chunk);
        max = max.max(d.score());
    }
    println!("{max:.4}  {}", if max >= THRESHOLD { "wake" } else { "-" });
}
