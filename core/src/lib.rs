//! Sora's brain, shared by the phone and the computer. Everything platform-specific comes in through two
//! traits: [`Http`] (the network stack) and [`Host`] (camera, storage, clock, sound, status).

#[cfg(feature = "denoise")]
pub mod denoise;
#[cfg(feature = "aec")]
pub mod aec;
pub mod calendar;
pub mod agent;
pub mod calc;
pub mod check;
pub mod attachments;
pub mod claim;
pub mod config;
pub mod connectors;
pub mod debts;
pub mod finance;
pub mod integrations;
pub mod lists;
#[cfg(feature = "live")]
pub mod live;
pub mod llm_stream;
pub mod memos;
pub mod memory;
pub mod net;
pub mod page;
pub mod pcm;
pub mod pairing;
pub mod pinning;
pub mod place;
pub mod redact;
pub mod resample;
pub mod rich_ui;
pub mod sessions;
pub mod slash;
pub mod speech;
pub mod text;
pub mod time;
pub mod tools;
#[cfg(feature = "ureq")]
pub mod ureq_http;
pub mod vad;
pub mod voice;

pub use agent::Agent;
pub use config::{parse_config, Config, Endpoint, Stt};

/// Blocking HTTP client provided by the platform (`ureq` on PCs).
pub trait Http: Sync {
    /// Sends a request, returns (status, body). Non-2xx is not an error here.
    fn send(&self, method: &str, url: &str, headers: &[(&str, &str)], body: &[u8]) -> Result<(u16, Vec<u8>), String>;
    /// POST whose response is read line by line as it arrives (server-sent events). `line` returns
    /// false to stop early. Returns the status; on non-2xx the body lines are still passed to `line`.
    fn stream_lines(&self, url: &str, headers: &[(&str, &str)], body: &[u8], line: &mut dyn FnMut(&str) -> bool)
        -> Result<u16, String>;
}

/// What the assistant reports while it works (shown in an app).
#[derive(Debug, Clone, PartialEq)]
pub enum Event {
    Status(String),
    Log(String),
    /// A tool call, or a short note like "⏹ dihentikan".
    Tool(String),
    Photo(Vec<u8>),
    Reply(String),
    /// Sora's reply as it is being written: the whole text so far (vault-restored), a few times a second.
    ReplyPart(String),
    /// Provider-reported USD and Tavily searches to add to the session total.
    Usage { usd: f64, searches: u32 },
    /// The conversation's title, written by the model after its first answer (or the stored one when reopened).
    Title(String),
}

/// Full-resolution JPEG and, when saving was asked, the SD card result (path or error).
pub type Photo = (Vec<u8>, Option<Result<String, String>>);

/// Everything the assistant needs from the device it runs on.
pub trait Host: Sync {
    fn event(&self, e: Event);
    /// The owner interrupted: stop as soon as possible.
    fn cancelled(&self) -> bool;
    /// The frame from the moment the current request ended; with `save`, also stored as that file name.
    fn photo(&self, save: Option<String>) -> Result<Photo, String>;
    /// The cameras this device can take a photo with right now, in preference order ("layar": the screen,
    /// "webcam": the computer's, facing the user). Empty = no camera: the camera tools aren't offered.
    fn camera_sources(&self) -> Vec<&'static str> {
        vec![]
    }
    /// `photo` from one of `camera_sources`.
    fn photo_from(&self, save: Option<String>, source: &str) -> Result<Photo, String> {
        let _ = source;
        self.photo(save)
    }
    /// Device status line for the model (battery, connection, temperature…).
    fn sysinfo(&self) -> String;
    /// Seconds since the Unix epoch, UTC offset in seconds and zone name ("WIB"); None = clock not set.
    fn now(&self) -> Option<(i64, i32, String)>;
    /// Small persistent key/value store (lists and notes).
    fn load(&self, key: &str) -> Option<String>;
    fn store(&self, key: &str, value: &str) -> Result<(), String>;
    /// Tools offered by connected devices (phone: messages, calls, calendar, music…), as OpenAI function
    /// specs. Empty when nothing is connected.
    fn extra_tools(&self) -> Vec<serde_json::Value> {
        vec![]
    }
    fn run_extra(&self, name: &str, _args: &serde_json::Value) -> Result<String, String> {
        Err(format!("perangkat untuk {name} tidak terhubung"))
    }
    /// Can read to-do attachments (`baca_lampiran`): phones and computers.
    fn reads_attachments(&self) -> bool {
        false
    }
    /// The user's position (lat, lon) for a nearby search: a fresh fix, taken now if needed. None = unknown.
    fn location(&self) -> Option<(f64, f64)> {
        None
    }
    /// The last known position of any age, never starting a new fix: what ordinary turns (the system prompt) use.
    fn location_cached(&self) -> Option<(f64, f64)> {
        self.location()
    }
    /// What this device is called in saved sessions ("HP", "laptop").
    fn device(&self) -> &'static str {
        "perangkat"
    }
}

/// Where spoken replies go: 16-bit mono PCM at 24 kHz, as the audio model streams it.
pub trait Speaker: Sync {
    fn open(&self) -> Result<Box<dyn Sink>, String>;
}

pub trait Sink {
    /// False = the output is gone, stop sending.
    fn write(&mut self, pcm: &[u8]) -> bool;
    /// Waits until the buffered audio has played; returns early (silencing it) once `cancel` says so.
    fn finish(self: Box<Self>, cancel: &dyn Fn() -> bool);
}
