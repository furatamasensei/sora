//! Transcribe a mic WAV (16 kHz mono i16) with Whisper: `cargo run --release --example stt -- model.bin file.wav [short]`
//! `short` shrinks the encoder context to the clip length (what the app does).
use whisper_rs::{FullParams, SamplingStrategy, WhisperContext, WhisperContextParameters};

fn main() {
    let a: Vec<String> = std::env::args().collect();
    let ctx = WhisperContext::new_with_params(&a[1], WhisperContextParameters::default()).expect("load model");
    let wav = std::fs::read(&a[2]).expect("read wav");
    let audio: Vec<f32> = wav[44..].chunks_exact(2).map(|c| i16::from_le_bytes([c[0], c[1]]) as f32 / 32768.0).collect();
    let t0 = std::time::Instant::now();
    let mut state = ctx.create_state().unwrap();
    let mut p = FullParams::new(SamplingStrategy::Greedy { best_of: 1 });
    p.set_language(Some("id"));
    p.set_n_threads(std::thread::available_parallelism().map_or(4, |n| n.get()) as i32);
    if a.get(3).is_some_and(|s| s == "short") {
        p.set_audio_ctx(((audio.len() as f32 / 16000.0 * 50.0) as i32 + 64).min(1500));
    }
    state.full(p, &audio).unwrap();
    let text: String = state.as_iter().filter_map(|s| s.to_str_lossy().ok().map(|t| t.into_owned())).collect();
    println!("[{:.1} s audio, {:.1} s proses] {}", audio.len() as f32 / 16000.0, t0.elapsed().as_secs_f32(), text.trim());
}
