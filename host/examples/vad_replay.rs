//! Does the VAD still open an utterance on each saved clip? `cargo run --example vad_replay -- <wav>...`.
use sora_core::vad::Vad;

fn main() {
    for f in std::env::args().skip(1) {
        let bytes = std::fs::read(&f).unwrap();
        let pcm: Vec<i16> = bytes[44..].chunks_exact(2).map(|c| i16::from_le_bytes([c[0], c[1]])).collect();
        let mut v = Vad::default();
        // half a second of the clip's own quietest stretch first, so the noise floor starts where it would live
        let mut n = v.push(&pcm[..pcm.len().min(8000)]).len();
        n += v.push(&pcm).len();
        n += v.push(&vec![0i16; 16_000]).len();
        let heard = std::fs::read_to_string(f.replace(".wav", ".txt")).unwrap_or_default();
        println!("{} {heard}", if n > 0 { "TRIGGER" } else { "quiet  " });
    }
}
