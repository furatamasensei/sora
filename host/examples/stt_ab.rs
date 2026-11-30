//! Replays saved utterances (WAV, 16 kHz mono) through speech-to-text variants and scores each against
//! the sentence that was said: `cargo run --example stt_ab -- "hai sora" /tmp/sora-utt/*.wav`.
//! Variants: Groq model × raw/denoised audio × prompt (none / expected wake word).
use sora_core::{speech, Endpoint, Stt};
use sora_host::assistant::{load_config, UreqHttp};
use sora_host::denoise::Denoiser;

fn main() {
    let mut args = std::env::args().skip(1);
    let expected = args.next().expect("usage: stt_ab <expected sentence> <wav>...");
    let files: Vec<String> = args.collect();
    let cfg = load_config().expect(".env");
    let Stt::Api(base) = &cfg.stt else { panic!("needs an API STT provider") };
    let http = UreqHttp::new();
    let models: Vec<String> = std::env::var("MODELS").map_or(vec!["whisper-large-v3".into(), "whisper-large-v3-turbo".into()], |m| m.split(',').map(String::from).collect());
    let prompts: [Option<&str>; 2] = [None, Some(cfg.wake.as_str())];
    let mut score = std::collections::BTreeMap::<String, (usize, usize)>::new();
    for f in &files {
        let bytes = std::fs::read(f).unwrap();
        let raw: Vec<i16> = bytes[44..].chunks_exact(2).map(|c| i16::from_le_bytes([c[0], c[1]])).collect();
        let clean = Denoiser::default().push(&raw);
        println!("== {f} ({:.1} s)", raw.len() as f32 / 16_000.0);
        for m in &models {
            let e = Endpoint { model: m.clone(), ..base.clone() };
            // Peak-normalised to ~-1 dBFS: does level alone change what Whisper hears?
            let peak = raw.iter().map(|v| v.unsigned_abs()).max().unwrap_or(1).max(1) as f32;
            let norm: Vec<i16> = raw.iter().map(|&v| (v as f32 * 29_000.0 / peak) as i16).collect();
            for (audio, pcm) in [("raw", &raw), ("denoise", &clean), ("norm", &norm)] {
                for p in prompts {
                    std::thread::sleep(std::time::Duration::from_millis(3100)); // Groq free tier: 20 requests/min
                    let t = speech::transcribe(&http, &e, pcm, p).unwrap_or_else(|err| format!("<{err}>"));
                    let ok = sora_core::text::said(&t, &expected);
                    let key = format!("{m} {audio} prompt={}", p.unwrap_or("-"));
                    println!("  {} {key:<45} {t}", if ok { "✓" } else { "✗" });
                    let s = score.entry(key).or_default();
                    s.0 += ok as usize;
                    s.1 += 1;
                }
            }
        }
    }
    println!("\n== accuracy vs \"{expected}\"");
    for (k, (ok, n)) in score {
        println!("  {:>3}/{n}  {k}", ok);
    }
}
