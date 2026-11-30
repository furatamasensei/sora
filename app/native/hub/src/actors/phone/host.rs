//! What Sora's core may use on the phone (`Host`): the UI, tools lent by Dart, storage, location.
use crate::signals::PhoneToolCall;
use rinf::RustSignal;
use serde_json::Value;
use std::path::PathBuf;
use std::sync::atomic::{AtomicU32, Ordering};
use std::sync::mpsc::Receiver;
use std::sync::Mutex;
use std::time::{Duration, Instant};
use yui_core::{Event, Host, Photo};
use super::{CANCEL};
use super::view::{log, with_view};

pub(super) struct PhoneHost {
    pub(super) dir: PathBuf,
    pub(super) tools: Vec<Value>,
    pub(super) tool_rx: Mutex<Receiver<(u32, bool, String)>>,
    pub(super) next_tool: AtomicU32,
    pub(super) tz: (i32, String),
    /// The last position fix, taken only when a nearby search needs one.
    pub(super) place: yui_core::place::Place,
}

impl Host for PhoneHost {
    fn event(&self, e: Event) {
        match e {
            Event::Usage { .. } | Event::Photo(_) => {}
            Event::Reply(s) => {
                log(format!("Sora: {s}"));
                with_view(|v| v.reply = s);
            }
            Event::Tool(s) => {
                let a = yui_core::agent::activity(s.split_whitespace().next().unwrap_or_default());
                log(s);
                with_view(|v| v.activity = a.into());
            }
            Event::Status(s) | Event::Log(s) => log(s),
        }
    }

    fn cancelled(&self) -> bool {
        CANCEL.load(Ordering::SeqCst)
    }

    fn photo(&self, _save: Option<String>) -> Result<Photo, String> {
        Err("kamera ada di kacamata, dan kacamata sedang tidak tersambung".into())
    }

    fn device(&self) -> &'static str {
        "HP"
    }

    fn location(&self) -> Option<(f64, f64)> {
        self.place.fresh(|| match self.run_extra("lokasi_sekarang", &serde_json::json!({})) {
            Ok(t) => yui_core::place::parse_fix(&t),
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
        "perangkat: Sora berjalan di HP pengguna (kacamata tidak tersambung, jadi tidak ada kamera); pesan, telepon, \
         kalender, musik dan navigasi tersedia lewat tools HP"
            .into()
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
        let deadline = Instant::now() + Duration::from_secs(25);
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

