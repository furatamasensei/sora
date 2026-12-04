//! What Sora's core may use on the phone (`Host`): the UI, tools lent by Dart, storage, location.
use crate::signals::PhoneToolCall;
use rinf::RustSignal;
use serde_json::Value;
use std::path::PathBuf;
use std::sync::atomic::{AtomicU32, Ordering};
use std::sync::mpsc::Receiver;
use std::sync::Mutex;
use std::time::{Duration, Instant};
use sora_core::{Event, Host, Photo};
use super::{ASSIST, CANCEL, SCREEN};
use super::view::{log, with_view};

pub(super) struct PhoneHost {
    pub(super) dir: PathBuf,
    pub(super) tools: Vec<Value>,
    pub(super) tool_rx: Mutex<Receiver<(u32, bool, String)>>,
    pub(super) next_tool: AtomicU32,
    pub(super) tz: (i32, String),
    /// The last position fix, taken only when a nearby search needs one.
    pub(super) place: sora_core::place::Place,
}

impl Host for PhoneHost {
    fn event(&self, e: Event) {
        match e {
            // each provider call's price (after its "📤 LLM"/"📤 TTS" line): text vs voice chat costs, measured
            Event::Usage { usd, .. } if usd > 0.0 => log(format!("💰 ${usd:.5}")),
            Event::Usage { .. } | Event::Photo(_) => {}
            Event::Reply(s) => {
                log(format!("Sora: {s}"));
                super::chat::shown(&s);
                with_view(|v| v.reply = s);
            }
            Event::Tool(s) => {
                let tool = s.split_whitespace().next().unwrap_or_default();
                match tool {
                    "hutang" => super::chat::changed("finance"),
                    "kalender" => super::chat::changed("agenda"),
                    "daftar" => {
                        super::chat::changed("todo");
                        super::chat::changed("agenda");
                    }
                    _ => {}
                }
                super::chat::tool(tool);
                log(s);
            }
            Event::ReplyPart(s) => {
                super::chat::part(&s);
                with_view(|v| v.reply = s);
            }
            Event::Title(t) => super::chat::title(&t),
            // what Sora is doing now (a code the app translates): thinking, a tool, an integration phase
            Event::Status(s) if s.starts_with("activity.") => {
                super::chat::activity(&s);
                with_view(|v| v.activity = s);
            }
            Event::Status(s) | Event::Log(s) => log(s),
        }
    }

    fn cancelled(&self) -> bool {
        CANCEL.load(Ordering::SeqCst)
    }

    fn photo(&self, _save: Option<String>) -> Result<Photo, String> {
        Err("HP ini tidak punya kamera".into())
    }

    /// No camera of its own; the screen the assistant card opened on, while it is open.
    fn camera_sources(&self) -> Vec<&'static str> {
        let has = SCREEN.lock().unwrap_or_else(|e| e.into_inner()).as_ref().is_some_and(|s| !s.0.is_empty());
        if has { vec!["layar"] } else { vec![] }
    }

    fn photo_from(&self, _save: Option<String>, source: &str) -> Result<Photo, String> {
        let jpeg = SCREEN.lock().unwrap_or_else(|e| e.into_inner()).as_ref().map(|s| s.0.clone()).filter(|j| !j.is_empty());
        match (source, jpeg) {
            ("layar", Some(j)) => Ok((j, None)),
            _ => Err("layar ini tidak bisa dilihat".into()),
        }
    }

    fn device(&self) -> &'static str {
        "HP"
    }

    fn location(&self) -> Option<(f64, f64)> {
        self.place.fresh(|| match self.run_extra("lokasi_sekarang", &serde_json::json!({})) {
            Ok(t) => sora_core::place::parse_fix(&t),
            Err(e) => {
                log(format!("lokasi: {e}"));
                None
            }
        })
    }

    fn location_cached(&self) -> Option<(f64, f64)> {
        self.place.cached()
    }

    fn sysinfo(&self) -> String {
        let base = "perangkat: Sora berjalan di HP pengguna (tidak ada kamera); pesan, telepon, musik dan \
                    navigasi tersedia lewat tools HP";
        if !ASSIST.load(Ordering::SeqCst) {
            return base.into();
        }
        // opened with the assistant gesture: what the user is looking at is the context of "ini", "catat ini", …
        let screen = SCREEN.lock().unwrap_or_else(|e| e.into_inner()).clone();
        match screen {
            Some((jpeg, text, url)) => {
                let see = if jpeg.is_empty() { "gambarnya tidak bisa dilihat (layar dilindungi app)" } else { "gambarnya lewat lihat_layar" };
                let link = if url.is_empty() { String::new() } else { format!("; link halaman: {url} (baca_halaman untuk isi lengkap)") };
                format!(
                    "{base}. Pengguna memanggil Sora lewat gestur asisten sambil melihat layar HP: {see}; teks di layar: «{text}»{link}. \
                     \"Ini\", dan perintah yang tidak menyebut objeknya (\"masukin dong\", \"catat\", \"simpan\"), merujuk ke layar itu: \
                     lihat layarnya dulu (lihat_layar) sebelum bertanya ke pengguna."
                )
            }
            None => format!("{base}. Pengguna memanggil Sora lewat gestur asisten, tapi layarnya tidak bisa dilihat."),
        }
    }

    fn now(&self) -> Option<(i64, i32, String)> {
        let t = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).ok()?.as_secs() as i64;
        Some((t, self.tz.0, self.tz.1.clone()))
    }

    fn load(&self, key: &str) -> Option<String> {
        std::fs::read_to_string(self.dir.join(format!("{key}.txt"))).ok()
    }

    fn store(&self, key: &str, value: &str) -> Result<(), String> {
        std::fs::write(self.dir.join(format!("{key}.txt")), value).map_err(|e| e.to_string())
    }

    fn reads_attachments(&self) -> bool {
        true
    }

    fn extra_tools(&self) -> Vec<Value> {
        self.tools.clone()
    }

    fn run_extra(&self, name: &str, args: &Value) -> Result<String, String> {
        let id = self.next_tool.fetch_add(1, Ordering::Relaxed) + 1;
        let rx = self.tool_rx.lock().map_err(|e| e.to_string())?;
        while rx.try_recv().is_ok() {}
        PhoneToolCall { id, name: name.into(), args: args.to_string() }.send_signal_to_dart();
        // a tool may first show the permission page (reading, a clip, the system dialog): the brain waits for it
        let deadline = Instant::now() + Duration::from_secs(90);
        loop {
            let left = deadline.saturating_duration_since(Instant::now());
            match rx.recv_timeout(left) {
                Ok((i, ok, text)) if i == id => return if ok { Ok(text) } else { Err(text) },
                Ok(_) => continue,
                Err(_) => return Err(format!("{name}: HP tidak menjawab")),
            }
        }
    }
}

