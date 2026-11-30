//! How much of each saved utterance RNNoise hears as a human voice: `cargo run --example voice_share -- <wav>...`.
fn main() {
    for f in std::env::args().skip(1) {
        let bytes = std::fs::read(&f).unwrap();
        let pcm: Vec<i16> = bytes[44..].chunks_exact(2).map(|c| i16::from_le_bytes([c[0], c[1]])).collect();
        let heard = std::fs::read_to_string(f.replace(".wav", ".txt")).unwrap_or_default();
        println!("{:>5.1}% voice  {heard}", 100.0 * sora_host::denoise::voice_share(&pcm));
    }
}
