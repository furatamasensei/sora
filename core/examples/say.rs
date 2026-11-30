//! Speaks a line with Sora's own TTS (provider and voice from `.env`) into a raw 24 kHz mono PCM file,
//! e.g. a realistic "hey sora" for wake-word tests:
//! `cargo run -p sora-core --features ureq --example say -- out.pcm "Hey Sora, jam berapa?"` then
//! `aplay -q -f S16_LE -r 24000 -c 1 out.pcm`.
use std::sync::{Arc, Mutex};
use sora_core::{speech, Event, Host, Photo, Sink, Speaker};

struct H;

impl Host for H {
    fn event(&self, e: Event) {
        eprintln!("  {e:?}");
    }
    fn cancelled(&self) -> bool {
        false
    }
    fn photo(&self, _: Option<String>) -> Result<Photo, String> {
        Err("tanpa kamera".into())
    }
    fn sysinfo(&self) -> String {
        String::new()
    }
    fn now(&self) -> Option<(i64, i32, String)> {
        None
    }
    fn load(&self, _: &str) -> Option<String> {
        None
    }
    fn store(&self, _: &str, _: &str) -> Result<(), String> {
        Ok(())
    }
}

struct ToFile(Arc<Mutex<Vec<u8>>>);

impl Speaker for ToFile {
    fn open(&self) -> Result<Box<dyn Sink>, String> {
        Ok(Box::new(Collect(self.0.clone(), vec![])))
    }
}

struct Collect(Arc<Mutex<Vec<u8>>>, Vec<u8>);

impl Sink for Collect {
    fn write(&mut self, pcm: &[u8]) -> bool {
        self.1.extend_from_slice(pcm);
        true
    }
    fn finish(self: Box<Self>, _: &dyn Fn() -> bool) {
        self.0.lock().unwrap().extend_from_slice(&self.1);
    }
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let [out, text] = args.as_slice() else { return eprintln!("pakai: say <out.pcm> <teks>") };
    let env = std::fs::read_to_string(concat!(env!("CARGO_MANIFEST_DIR"), "/../.env")).expect(".env");
    let cfg = sora_core::parse_config(&env).unwrap_or_else(|m| panic!("pengaturan kurang: {m:?}"));
    let tts = cfg.tts.clone().expect("TTS_PROVIDER kosong");
    let file = ToFile(Arc::default());
    speech::say(&sora_core::ureq_http::UreqHttp::new(), &H, &file, &tts, &cfg.voice, text);
    let pcm = file.0.lock().unwrap().clone();
    assert!(!pcm.is_empty(), "TTS tidak menghasilkan suara");
    std::fs::write(out, pcm).expect("tulis");
}
