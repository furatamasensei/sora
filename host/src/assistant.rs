//! Desktop host for Sora's brain (`sora-core`): runs it on a worker thread and supplies what only the PC
//! has — `ureq` networking, speech on the default speaker (cpal), local Whisper, the owner-voice model, and the board
//! (camera, SD) reached through the GUI's serial link.
use crate::speaker;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{Receiver, Sender, channel};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use whisper_rs::{FullParams, SamplingStrategy, WhisperContext, WhisperContextParameters};
use sora_core::agent::{Heard, hear_command, hear_wake};
pub use sora_core::{Config, Stt};
use sora_core::voice::Embed;
use sora_core::{Agent, Event, Host, Photo, speech};

/// shortcut: one fixed .env at the repo root (works for `cargo run` and the ~/.local/bin copy on this machine);
/// move to a config dir if the app is ever shipped to other machines.
pub const ENV_PATH: &str = concat!(env!("CARGO_MANIFEST_DIR"), "/../.env");

/// Reads `.env`. Err = names of the variables that are missing or empty (the assistant must not start).
pub fn load_config() -> Result<Config, Vec<String>> {
    load_config_or("")
}

/// The repo's .env when there is one (a dev machine with its own keys); else `fallback`: the app's built-in
/// settings plus the signed-in session token as every provider's key (the server proxies the calls).
pub fn load_config_or(fallback: &str) -> Result<Config, Vec<String>> {
    let cfg = sora_core::parse_config(&std::fs::read_to_string(ENV_PATH).unwrap_or_else(|_| fallback.to_string()))?;
    match &cfg.stt {
        Stt::Local(w) if !std::path::Path::new(w).is_file() => Err(vec![format!("WHISPER_MODEL (file tidak ada: {w})")]),
        _ => Ok(cfg),
    }
}

/// `mark`: id of the full-resolution frame the board pinned when the user stopped talking (not when
/// the model asks: by then the device may already be put down). None = camera was asleep.
pub enum Job {
    /// Utterance heard while idle: is it the wake word (optionally followed by a command)?
    Wake { pcm: Vec<i16>, mark: Option<u32> },
    Command { pcm: Vec<i16>, mark: Option<u32> },
    /// The wake ONNX detector already heard the wake word: its follow-up needs no voiceprint.
    TrustOwner,
    Text { text: String, mark: Option<u32> },
    Reset,
    /// One take of the owner's voice; after `ENROLL_TAKES` the voiceprint is saved.
    Enroll(Vec<i16>),
    /// Start enrollment over (clears earlier takes).
    EnrollStart,
    ForgetVoice,
    SetThreshold(f32),
    /// The owner's voiceprint from the account: saved and used instead of recording it here.
    SetVoiceprint(speaker::Voiceprint),
    /// The chat: continue the stored conversation `id` (its turns become the memory).
    Open { id: String },
    /// The chat: a photo or file for the next typed message.
    Attach { name: String, mime: String, bytes: Vec<u8> },
    /// The chat: read this reply aloud once, on the laptop's speaker.
    Speak { text: String },
}

pub use sora_core::voice::{enroll_lines, ENROLL_TAKES};

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Next {
    /// Back to waiting for the wake word.
    Idle,
    /// Listen for a command without the wake word (chime = just woken, not a follow-up).
    Listen { chime: bool },
    /// Not the owner's voice: ignore it and stay in whatever state the GUI was in.
    Rejected,
}

pub enum Out {
    Status(String),
    Log(String),
    Heard(String),
    Tool(String),
    Photo(Vec<u8>),
    Reply(String),
    /// The reply being written: the whole text so far.
    ReplyPart(String),
    /// The finished reply as `/sessions` keeps it (secrets as `[rahasia]`): what feedback may send.
    Saved(String),
    /// The conversation the next turn belongs to; with `turns` (JSON) when it was just opened or started anew.
    Session { id: String, turns: Option<String> },
    /// The conversation's title.
    Title(String),
    Error(String),
    /// Every job ends with exactly one of these.
    Done(Next),
    /// Owner voiceprint threshold, None = not enrolled (assistant answers anyone).
    Voice(Option<f32>),
    /// The voiceprint file was written here (recorded or re-thresholded; not one from the account).
    VoiceSaved,
    /// Enrollment takes recorded so far.
    Enrolled(usize),
    /// Verdict on speech heard while busy (`Assistant::check_barge`): owner = the reply was cancelled.
    Barge { id: u64, owner: bool },
    /// Spend to add to the session total: provider-reported USD, and Tavily searches (1 credit each).
    Usage { usd: f64, searches: u32 },
    /// Fetch pinned frame `mark` from the board (and save it to its SD card as `save`); answer on
    /// `Assistant::photo`.
    NeedPhoto { mark: u32, save: Option<String> },
    /// Run a phone tool through the glasses; answer on `Assistant::extra` with the same id.
    NeedExtra { id: u32, name: String, args: String },
    /// Reply audio for the glasses' speaker (24 kHz mono PCM16), one chunk as it arrives.
    Say(Vec<u8>),
    /// The reply clip is over: let the glasses play out their DMA tail.
    SayEnd,
}

pub type PhotoReply = Result<Photo, String>;

/// Output side of the worker, cloneable so helper threads (voice, barge-in guard) can report too.
#[derive(Clone)]
struct Emit {
    out: Sender<Out>,
    notify: crate::Notify,
}

impl Emit {
    fn send(&self, o: Out) {
        let _ = self.out.send(o);
        (self.notify)();
    }
}

pub struct Assistant {
    jobs: Sender<Job>,
    /// Stops the reply being written or spoken (the chat's stop button).
    pub cancel: Arc<AtomicBool>,
    pub rx: Receiver<Out>,
    pub cfg: Config,
    /// Speak replies to voice commands (GUI toggle; typed commands are never spoken).
    pub speak: Arc<AtomicBool>,
    /// Play replies through the glasses' speaker instead of the laptop's (the hub routes by the winning ear).
    pub glasses: Arc<AtomicBool>,
    guard: Sender<(u64, Vec<i16>, bool)>,
    pub photo: Sender<PhotoReply>,
    /// Device status line from the GUI (board, chip temperature…), given to the model with the time.
    pub sysinfo: Arc<Mutex<String>>,
    /// The cameras Sora may use right now (`Host::camera_sources`), kept current by the hub.
    pub cams: Arc<Mutex<Vec<&'static str>>>,
    /// Tools of the phone connected to the glasses (refreshed by the GUI), its GPS fix, and the
    /// channel phone-tool results come back on.
    pub phone_tools: Arc<Mutex<Vec<serde_json::Value>>>,
    pub location: Arc<Mutex<Option<(f64, f64)>>>,
    pub extra: Sender<(u32, bool, String)>,
    /// Set by `new_session`: the worker starts the next voice turn on an empty history.
    fresh: Arc<AtomicBool>,
}

impl Assistant {
    pub fn spawn(cfg: Config, notify: crate::Notify) -> Self {
        crate::browser::start();
        let (jobs, job_rx) = channel();
        let (out_tx, rx) = channel();
        let speak = Arc::new(AtomicBool::new(true));
        let glasses = Arc::new(AtomicBool::new(false));
        let emit = Emit { out: out_tx, notify };
        let (photo, photo_rx) = channel();
        let (extra, extra_rx) = channel();
        let host = Arc::new(DeskHost {
            phone_tools: Arc::default(),
            location: Arc::default(),
            extra_rx: Mutex::new(extra_rx),
            next_extra: std::sync::atomic::AtomicU32::new(0),
            emit: emit.clone(),
            cancel: Arc::new(AtomicBool::new(false)),
            photo_rx: Mutex::new(photo_rx),
            mark: Mutex::new(None),
            sysinfo: Arc::new(Mutex::new(String::new())),
            cams: Arc::new(Mutex::new(vec![])),
        });
        let guard = spawn_guard(emit, host.cancel.clone());
        let cancel = host.cancel.clone();
        let fresh = Arc::new(AtomicBool::new(false));
        let (shown, sysinfo, cams, speak_w) = (cfg.clone(), host.sysinfo.clone(), host.cams.clone(), speak.clone());
        let (glasses_w, fresh_w) = (glasses.clone(), fresh.clone());
        let (phone_tools, location) = (host.phone_tools.clone(), host.location.clone());
        std::thread::spawn(move || {
            let mut agent = Agent::new(cfg);
            agent.expires = false; // the chat keeps its conversation until the user starts a new one
            agent.rich_ui = true; // the desktop chat draws UI blocks
            let mut w = Worker { agent, host, http: UreqHttp::new(), whisper: None, speaker: None, voice: speaker::load_voiceprint(), takes: vec![], speak: speak_w, glasses: glasses_w, owner_ok_until: None, fresh: fresh_w };
            // Load models up front so the first "sora …" isn't lost to a multi-second model load.
            if let Stt::Local(path) = &w.agent.cfg.stt {
                let path = path.clone();
                if let Err(e) = w.load_whisper(&path) {
                    w.emit(Out::Error(e));
                }
            }
            match speaker::Speaker::load() {
                Ok(s) => w.speaker = Some(s),
                Err(e) => w.emit(Out::Error(e)),
            }
            w.emit(Out::Log(format!(
                "cek suara pemilik: model {}, rekaman {}",
                if w.speaker.is_some() { "termuat" } else { "GAGAL" },
                if w.voice.is_some() { "ada" } else { "tidak ada" }
            )));
            w.make_ack();
            w.emit(Out::Voice(w.voice.as_ref().map(|v| v.threshold)));
            w.emit(Out::Done(Next::Idle));
            for job in job_rx {
                // TrustOwner only opens the owner window: no Done, so the hub keeps the listen state
                // the wake had just set.
                let trust = matches!(job, Job::TrustOwner);
                let next = w.run(job).unwrap_or_else(|e| {
                    w.emit(Out::Error(e));
                    Next::Idle
                });
                if !trust {
                    w.emit(Out::Done(next));
                }
            }
        });
        Self { jobs, cancel, rx, cfg: shown, speak, glasses, guard, photo, sysinfo, cams, phone_tools, location, extra, fresh }
    }

    pub fn send(&self, j: Job) {
        let _ = self.jobs.send(j);
    }

    /// Sora was waiting for the wake word: the conversation is over, the next voice turn starts a new one
    /// (like closing ChatGPT's voice mode).
    pub fn new_session(&self) {
        self.fresh.store(true, Ordering::Relaxed);
    }

    /// Play this job's reply on the glasses' I2S speaker instead of the laptop's (Mode A with a live link).
    pub fn speak_on_glasses(&self, on: bool) {
        self.glasses.store(on, Ordering::Relaxed);
    }

    /// Speech heard while the reply is playing: if it is the owner's voice, the current reply is
    /// cancelled at once (answer: `Out::Barge`). Its own voice from the speaker scores ≤0.22 against
    /// the owner voiceprint, so it can't interrupt itself. `trusted` (the conversation started from a
    /// KWS wake) skips the voiceprint: there the speaker is the owner.
    pub fn check_barge(&self, id: u64, pcm: Vec<i16>, trusted: bool) {
        let _ = self.guard.send((id, pcm, trusted));
    }
}

/// Barge-in checker on its own thread with its own voice model: the worker is busy (waiting on the LLM
/// or playing audio) exactly when an interruption has to be noticed.
fn spawn_guard(emit: Emit, cancel: Arc<AtomicBool>) -> Sender<(u64, Vec<i16>, bool)> {
    let (tx, rx) = channel::<(u64, Vec<i16>, bool)>();
    std::thread::spawn(move || {
        let Ok(mut s) = speaker::Speaker::load() else { return };
        for (id, pcm, trusted) in rx {
            let owner = if trusted {
                emit.send(Out::Log("🗣 barge: trusted".into()));
                true
            } else {
                // Re-read each time: enrollment / threshold changes happen in the worker.
                match speaker::load_voiceprint() {
                    Some(mut vp) => {
                        // Stricter than a command: an "umm", "by the way" or the next question used to
                        // cut the reply off. Capped so a loose enrolled threshold can't block barge.
                        vp.threshold = (vp.threshold + 0.12).min(0.80);
                        let scores = s.owner_parts(&pcm, &vp).1;
                        let max = scores.iter().copied().fold(0.0, f32::max);
                        let owner = max >= vp.threshold;
                        emit.send(Out::Log(format!(
                            "🗣 barge skor {max:.2} (ambang {:.2}) → {}",
                            vp.threshold,
                            if owner { "owner" } else { "bukan" }
                        )));
                        owner
                    }
                    None => false, // without a voiceprint its own voice would interrupt it
                }
            };
            if owner {
                cancel.store(true, Ordering::Relaxed);
            }
            emit.send(Out::Barge { id, owner });
        }
    });
    tx
}

/// What `sora-core` sees of the PC.
struct DeskHost {
    emit: Emit,
    /// Set by the barge-in guard; the core checks it between steps and while speaking.
    cancel: Arc<AtomicBool>,
    photo_rx: Mutex<Receiver<PhotoReply>>,
    /// Board frame pinned when the current request finished being spoken/typed.
    mark: Mutex<Option<u32>>,
    sysinfo: Arc<Mutex<String>>,
    cams: Arc<Mutex<Vec<&'static str>>>,
    phone_tools: Arc<Mutex<Vec<serde_json::Value>>>,
    location: Arc<Mutex<Option<(f64, f64)>>>,
    extra_rx: Mutex<Receiver<(u32, bool, String)>>,
    next_extra: std::sync::atomic::AtomicU32,
}

impl Host for DeskHost {
    fn event(&self, e: Event) {
        self.emit.send(match e {
            Event::Status(s) => Out::Status(s),
            Event::Log(s) => Out::Log(s),
            Event::Tool(s) => Out::Tool(s),
            Event::Photo(j) => Out::Photo(j),
            Event::Reply(s) => Out::Reply(s),
            Event::ReplyPart(s) => Out::ReplyPart(s),
            Event::Usage { usd, searches } => Out::Usage { usd, searches },
            Event::Title(t) => Out::Title(t),
        });
    }

    fn cancelled(&self) -> bool {
        self.cancel.load(Ordering::Relaxed)
    }

    fn photo(&self, save: Option<String>) -> Result<Photo, String> {
        let mark = self.mark.lock().unwrap().ok_or("kamera sedang tidur saat kamu bicara, jadi tidak ada foto")?;
        let rx = self.photo_rx.lock().unwrap();
        while rx.try_recv().is_ok() {} // drop a late answer to an earlier request
        self.emit.send(Out::NeedPhoto { mark, save });
        rx.recv_timeout(Duration::from_secs(10)).map_err(|_| "board tidak mengirim foto".to_string())?
    }

    fn camera_sources(&self) -> Vec<&'static str> {
        let mut cams = self.cams.lock().unwrap().clone();
        if !crate::devices::camera_names().is_empty() {
            cams.push("webcam"); // enumerated when Sora asks, so nothing touches the camera stack at idle
        }
        if cfg!(any(target_os = "linux", windows)) {
            cams.push("layar"); // the laptop's own screen is always there to capture
        }
        cams
    }

    fn photo_from(&self, save: Option<String>, source: &str) -> Result<Photo, String> {
        let shot = match source {
            "webcam" => Some(crate::webcam::capture()),
            "layar" => Some(crate::screen::capture()),
            _ => None,
        };
        if let Some(jpeg) = shot {
            let jpeg = jpeg?;
            // the computer has no SD card: a photo asked to be saved goes to ~/esp32-checker/photos
            let saved = save.map(|name| {
                let dir = crate::hub::out_dir().join("photos");
                std::fs::create_dir_all(&dir).and_then(|_| std::fs::write(dir.join(&name), &jpeg)).map(|_| dir.join(name).display().to_string()).map_err(|e| e.to_string())
            });
            return Ok((jpeg, saved));
        }
        self.photo(save)
    }

    fn device(&self) -> &'static str {
        "laptop"
    }

    fn sysinfo(&self) -> String {
        self.sysinfo.lock().map(|s| s.clone()).unwrap_or_default()
    }

    #[cfg(windows)]
    fn now(&self) -> Option<(i64, i32, String)> {
        // MSVC's tm has no gmtoff/zone: the offset is the local wall clock read as UTC minus now.
        // SAFETY: localtime_s only writes into `tm`.
        let (t, tm) = unsafe {
            let t = libc::time(std::ptr::null_mut());
            let mut tm: libc::tm = std::mem::zeroed();
            (libc::localtime_s(&mut tm, &t) == 0).then_some((t, tm))?
        };
        let wall = format!("{:04}-{:02}-{:02}T{:02}:{:02}:{:02}", tm.tm_year + 1900, tm.tm_mon + 1, tm.tm_mday, tm.tm_hour, tm.tm_min, tm.tm_sec);
        let (local, _) = sora_core::time::parse_local(&wall)?;
        Some((t, (local - t) as i32, String::new()))
    }

    #[cfg(not(windows))]
    fn now(&self) -> Option<(i64, i32, String)> {
        // SAFETY: localtime_r only writes into `tm`; tm_zone points at libc's static zone names.
        unsafe {
            let t = libc::time(std::ptr::null_mut());
            let mut tm: libc::tm = std::mem::zeroed();
            libc::localtime_r(&t, &mut tm);
            let zone = if tm.tm_zone.is_null() { String::new() } else { std::ffi::CStr::from_ptr(tm.tm_zone).to_string_lossy().into_owned() };
            Some((t, tm.tm_gmtoff as i32, zone))
        }
    }

    fn load(&self, key: &str) -> Option<String> {
        std::fs::read_to_string(store_dir().join(format!("{key}.json"))).ok()
    }

    fn store(&self, key: &str, value: &str) -> Result<(), String> {
        std::fs::write(store_dir().join(format!("{key}.json")), value).map_err(|e| e.to_string())
    }

    fn reads_attachments(&self) -> bool {
        true
    }

    /// The laptop's own tools, plus whatever the phone connected to the glasses offers.
    fn extra_tools(&self) -> Vec<serde_json::Value> {
        let mut v = laptop_tools();
        v.extend(self.phone_tools.lock().map(|t| t.clone()).unwrap_or_default());
        v
    }

    fn run_extra(&self, name: &str, args: &serde_json::Value) -> Result<String, String> {
        if let Some(r) = run_laptop_tool(name, args) {
            return r;
        }
        let id = self.next_extra.fetch_add(1, Ordering::Relaxed) + 1;
        let rx = self.extra_rx.lock().unwrap();
        while rx.try_recv().is_ok() {}
        self.emit.send(Out::NeedExtra { id, name: name.into(), args: args.to_string() });
        let deadline = std::time::Instant::now() + Duration::from_secs(25);
        loop {
            let left = deadline.saturating_duration_since(std::time::Instant::now());
            match rx.recv_timeout(left) {
                Ok((rid, ok, text)) if rid == id => return if ok { Ok(text) } else { Err(text) },
                Ok(_) => continue, // a late answer to an older call
                Err(_) => return Err("HP tidak menjawab".into()),
            }
        }
    }

    fn location(&self) -> Option<(f64, f64)> {
        *self.location.lock().unwrap()
    }
}

/// Things only the laptop does: show something on the big screen.
fn laptop_tools() -> Vec<serde_json::Value> {
    let f = |name: &str, desc: &str, key: &str, kd: &str| {
        serde_json::json!({"type": "function", "function": {"name": name, "description": desc,
            "parameters": {"type": "object", "properties": {key: {"type": "string", "description": kd}}, "required": [key]}}})
    };
    vec![
        f("buka_di_laptop", "Buka sesuatu di layar laptop pengguna: URL, atau kata kunci untuk dicari di browser. Pakai saat pengguna minta \"buka di laptop\" atau butuh layar besar.", "apa", "URL atau kata kunci."),
        f("putar_musik_laptop", "Putar musik di laptop (YouTube Music) saat pengguna minta musik di laptop/komputer.", "cari", "Judul lagu/album/artis."),
    ]
    .into_iter()
    .chain(crate::browser::tools())
    .collect()
}

/// Set when a browser tool started a video/sound: the spoken reply would play over it, so it stays text only.
static MEDIA_STARTED: AtomicBool = AtomicBool::new(false);

fn run_laptop_tool(name: &str, args: &serde_json::Value) -> Option<Result<String, String>> {
    if let Some(r) = crate::browser::run_tool(name, args) {
        if r.as_ref().is_ok_and(|s| s.contains("MEDIA_DIPUTAR")) {
            MEDIA_STARTED.store(true, Ordering::SeqCst);
        }
        return Some(r);
    }
    let arg = |k: &str| args[k].as_str().unwrap_or("").trim().to_string();
    let url = match name {
        "buka_di_laptop" => laptop_url(&arg("apa")),
        "putar_musik_laptop" => format!("https://music.youtube.com/search?q={}", sora_core::net::encode(&arg("cari"))),
        _ => return None,
    };
    // In the user's own browser through the extension when it's there, so Sora can carry on inside the page.
    let since = crate::browser::connections();
    if crate::browser::connected() && crate::browser::open(&url).is_ok() {
        return Some(Ok(format!("Sudah dibuka di browser laptop: {url}. Pakai browser_lihat untuk melihat isinya.")));
    }
    // Windows: the URL protocol handler opens the default browser (no cmd quoting of & in the URL).
    let opener = if cfg!(windows) {
        std::process::Command::new("rundll32").args(["url.dll,FileProtocolHandler", &url]).spawn()
    } else {
        std::process::Command::new(if cfg!(target_os = "macos") { "open" } else { "xdg-open" }).arg(&url).spawn()
    };
    Some(match opener {
        // Browser was closed: let its extension connect before Sora's next browser tool.
        Ok(_) if crate::browser::wait_reconnect(since, Duration::from_secs(15)) => {
            Ok(format!("Sudah dibuka di browser laptop: {url}. Pakai browser_lihat untuk melihat isinya."))
        }
        Ok(_) => Ok(format!("Sudah dibuka di laptop: {url}")),
        Err(e) => Err(format!("gagal membuka di laptop: {e}")),
    })
}

/// What `buka_di_laptop` opens: a URL as is; keywords naming YouTube as a YouTube search (the model
/// often sends "youtube review iphone 8", which a Google search turned into the wrong page); else Google.
fn laptop_url(a: &str) -> String {
    if a.starts_with("http://") || a.starts_with("https://") {
        return a.to_string();
    }
    let mut words: Vec<&str> = a.split_whitespace().collect();
    let n = words.len();
    words.retain(|w| !w.trim_matches(|c: char| !c.is_alphanumeric()).eq_ignore_ascii_case("youtube"));
    if words.len() == n {
        return format!("https://www.google.com/search?q={}", sora_core::net::encode(a));
    }
    while words.last().is_some_and(|w| ["di", "ke", "on", "in"].contains(&w.to_lowercase().as_str())) {
        words.pop();
    }
    if words.is_empty() { "https://www.youtube.com".into() } else { format!("https://www.youtube.com/results?search_query={}", sora_core::net::encode(&words.join(" "))) }
}

/// Lists and notes on the PC (on the glasses they live on the SD card).
fn store_dir() -> std::path::PathBuf {
    let d = crate::home().join("esp32-checker/store");
    let _ = std::fs::create_dir_all(&d);
    d
}

pub use sora_core::ureq_http::UreqHttp;

/// Sora's greeting when called by name, in the configured voice. Made once by the audio model and
/// cached as raw 24 kHz PCM, so it plays instantly; until then the hub beeps.
pub fn ack_path(voice: &str) -> std::path::PathBuf {
    // FNV-1a of text + style version keeps a reworded or restyled ack from being served the stale clip.
    let h = format!("{ACK_TEXT}|{ACK_STYLE_VERSION}")
        .bytes()
        .fold(0xcbf2_9ce4_8422_2325u64, |h, b| (h ^ b as u64).wrapping_mul(0x100_0000_01b3));
    crate::hub::out_dir().join(format!("ack-{voice}-{:08x}.pcm", h as u32))
}
const ACK_TEXT: &str = "Hi";
/// Bump whenever the TTS style prompt changes, so the cached clip is regenerated.
const ACK_STYLE_VERSION: u32 = 2;

/// Collects the audio model's PCM into a file instead of playing it.
struct ToFile(std::path::PathBuf);

impl sora_core::Speaker for ToFile {
    fn open(&self) -> Result<Box<dyn sora_core::Sink>, String> {
        Ok(Box::new(FileSink(self.0.clone(), vec![])))
    }
}

struct FileSink(std::path::PathBuf, Vec<u8>);

impl sora_core::Sink for FileSink {
    fn write(&mut self, pcm: &[u8]) -> bool {
        self.1.extend_from_slice(pcm);
        true
    }

    fn finish(self: Box<Self>, _: &dyn Fn() -> bool) {
        // Written via a temp name so a half-made clip is never played.
        let tmp = self.0.with_extension("tmp");
        if !self.1.is_empty() && std::fs::write(&tmp, &self.1).is_ok() {
            let _ = std::fs::rename(tmp, &self.0);
        }
    }
}

/// Spoken replies on the computer's default speaker (24 kHz mono PCM from the audio model; any OS, see audio.rs).
struct Aplay;

impl sora_core::Speaker for Aplay {
    fn open(&self) -> Result<Box<dyn sora_core::Sink>, String> {
        Ok(Box::new(AplaySink(crate::audio::Output::open()?)))
    }
}

struct AplaySink(std::sync::Arc<crate::audio::Output>);

/// Loudness of the reply as it plays: (when each 50 ms block plays, its 0..1 level). PCM arrives ahead
/// of playback, so blocks are queued on a play clock, not stamped when written.
static SPOKEN: std::sync::Mutex<(Option<Instant>, std::collections::VecDeque<(Instant, f32)>)> =
    std::sync::Mutex::new((None, std::collections::VecDeque::new()));

/// Level (0..1, same log scale as the mic meter) of the reply sound playing right now; 0 when silent.
pub fn speak_level() -> f32 {
    let mut g = SPOKEN.lock().unwrap();
    let now = Instant::now();
    while g.1.front().is_some_and(|&(t, _)| t + Duration::from_millis(50) < now) {
        g.1.pop_front();
    }
    g.1.front().filter(|&&(t, _)| t <= now).map_or(0.0, |&(_, l)| l)
}

/// Queues the loudness of `pcm` (24 kHz mono i16) on the play clock, for `speak_level`.
fn queue_levels(pcm: &[u8]) {
    let mut g = SPOKEN.lock().unwrap();
    let now = Instant::now();
    let mut at = g.0.filter(|&c| c > now).unwrap_or(now);
    for block in pcm.chunks(2400) {
        // 1200 samples of 24 kHz i16 = 50 ms
        let n = (block.len() / 2).max(1) as f32;
        let rms = (block.chunks_exact(2).map(|c| f32::from(i16::from_le_bytes([c[0], c[1]])).powi(2)).sum::<f32>() / n).sqrt();
        g.1.push_back((at, ((rms.max(1.0).log10() - 1.5) / 3.0).clamp(0.0, 1.0)));
        at += Duration::from_secs_f32(n / 24_000.0);
    }
    g.0 = Some(at);
}

/// Bumped by each `play_clip`: the clip playing stops once it no longer matches.
static CLIP_GEN: std::sync::atomic::AtomicU32 = std::sync::atomic::AtomicU32::new(0);

/// A prerecorded clip (onboarding, 24 kHz mono PCM16) on the PC speaker, at its own loudness. A new clip
/// stops the one playing; an empty one only stops it.
pub fn play_clip(pcm: Vec<u8>) {
    let id = CLIP_GEN.fetch_add(1, Ordering::SeqCst) + 1;
    spoken_reset();
    if pcm.is_empty() {
        return;
    }
    std::thread::spawn(move || {
        let Ok(out) = crate::audio::Output::open() else {
            return; // no speaker: the clip's text still shows
        };
        let current = || CLIP_GEN.load(Ordering::SeqCst) == id;
        for part in pcm.chunks(4800) {
            if !current() {
                break;
            }
            queue_levels(part);
            out.write(part);
            // keep ~0.3 s queued ahead: a newer clip then cuts in quickly
            while current() && out.queued_secs() > 0.3 {
                std::thread::sleep(Duration::from_millis(20));
            }
        }
        while current() && out.playing() {
            std::thread::sleep(Duration::from_millis(30));
        }
        out.close();
    });
}

fn spoken_reset() {
    *SPOKEN.lock().unwrap() = (None, std::collections::VecDeque::new());
}

impl sora_core::Sink for AplaySink {
    fn write(&mut self, pcm: &[u8]) -> bool {
        // +6 dB: the audio model's replies peak around -12.7 dBFS (measured), ~9 dB under ordinary clips,
        // so they played noticeably quieter; clamped so a rare loud peak saturates instead of wrapping.
        let boosted: Vec<u8> = pcm
            .chunks_exact(2)
            .flat_map(|c| i16::from_le_bytes([c[0], c[1]]).saturating_mul(2).to_le_bytes())
            .collect();
        let pcm = &boosted[..];
        queue_levels(pcm);
        self.0.write(pcm);
        true
    }

    fn finish(self: Box<Self>, cancel: &dyn Fn() -> bool) {
        // the device keeps playing what is queued; keep checking so an interruption still cuts it short
        while self.0.playing() {
            if cancel() {
                spoken_reset();
                break;
            }
            std::thread::sleep(Duration::from_millis(30));
        }
    }
}

impl Drop for AplaySink {
    fn drop(&mut self) {
        self.0.close(); // cancelled mid-stream: cut the sound now, not after the queue
    }
}

/// Where a job's reply is played: the computer's speaker, or the glasses' I2S through the hub.
#[derive(Clone)]
enum ReplyOut {
    Laptop,
    Glasses(Emit),
}

impl sora_core::Speaker for ReplyOut {
    fn open(&self) -> Result<Box<dyn sora_core::Sink>, String> {
        match self {
            Self::Laptop => sora_core::Speaker::open(&Aplay),
            Self::Glasses(emit) => Ok(Box::new(GlassesSink {
                emit: emit.clone(),
                sent: Instant::now(),
                bytes: 0,
            })),
        }
    }
}

/// Streams the reply to the hub as `Out::Say`, so it goes out of the glasses' speaker as it arrives.
struct GlassesSink {
    emit: Emit,
    sent: Instant,
    bytes: usize,
}

impl sora_core::Sink for GlassesSink {
    fn write(&mut self, pcm: &[u8]) -> bool {
        // 1.1x real time: a burst truncates a serial frame (the port's write timeout is 50 ms), so the board
        // answers `frame rusak (CRC)` and its 64-chunk SAY_Q drops the rest of the reply.
        let due = self.sent + Duration::from_secs_f64(self.bytes as f64 / 52_800.0);
        if let Some(wait) = due.checked_duration_since(Instant::now()) {
            std::thread::sleep(wait);
        }
        self.emit.send(Out::Say(pcm.to_vec()));
        self.bytes += pcm.len();
        true
    }

    fn finish(self: Box<Self>, _cancel: &dyn Fn() -> bool) {
        self.emit.send(Out::SayEnd);
    }
}

struct Worker {
    agent: Agent,
    host: Arc<DeskHost>,
    http: UreqHttp,
    whisper: Option<WhisperContext>,
    speaker: Option<speaker::Speaker>,
    voice: Option<speaker::Voiceprint>,
    takes: Vec<Vec<f32>>,
    speak: Arc<AtomicBool>,
    glasses: Arc<AtomicBool>,
    /// The owner was verified when the wake was heard: their follow-up commands skip `owner_audio`
    /// until then (outdoors the mic is too far from the enrolled voiceprint to pass again).
    owner_ok_until: Option<Instant>,
    fresh: Arc<AtomicBool>,
}

impl Worker {
    fn emit(&self, o: Out) {
        self.host.emit.send(o);
    }

    fn make_ack(&self) {
        let (Some(e), voice) = (&self.agent.cfg.tts, &self.agent.cfg.voice) else { return };
        let path = ack_path(voice);
        if !path.exists() {
            speech::say(&self.http, &*self.host, &ToFile(path), e, voice, ACK_TEXT);
        }
    }

    fn voice_on(&self) -> Option<sora_core::Endpoint> {
        self.speak.load(Ordering::Relaxed).then(|| self.agent.cfg.tts.clone()).flatten()
    }

    fn run(&mut self, job: Job) -> Result<Next, String> {
        let spoken = matches!(job, Job::Wake { .. } | Job::Command { .. });
        if matches!(job, Job::Wake { .. } | Job::Command { .. } | Job::Text { .. }) {
            self.host.cancel.store(false, Ordering::Relaxed); // a stale barge-in must not kill the new request
            if self.fresh.swap(false, Ordering::Relaxed) {
                self.agent.reset();
                self.emit(Out::Log("🆕 percakapan baru".into()));
            }
            self.emit(Out::Session { id: self.agent.session_id().into(), turns: None });
        }
        let (text, mark) = match job {
            Job::Reset => {
                self.agent.reset();
                self.emit(Out::Session { id: self.agent.session_id().into(), turns: Some("[]".into()) });
                return Ok(Next::Idle);
            }
            Job::Attach { name, mime, bytes } => {
                self.agent.attach(&name, &mime, bytes);
                return Ok(Next::Idle);
            }
            Job::Open { id } => {
                match sora_core::sessions::load(&self.agent.cfg, &self.http, &id) {
                    Ok(s) => {
                        self.agent.open(&id, s.started, s.title.clone(), &s.turns);
                        self.emit(Out::Session { id, turns: Some(serde_json::Value::Array(s.turns).to_string()) });
                        if let Some(t) = s.title {
                            self.emit(Out::Title(t));
                        }
                    }
                    Err(e) => self.emit(Out::Log(format!("⚠ buka percakapan: {e}"))),
                }
                return Ok(Next::Idle);
            }
            Job::Speak { text } => {
                if let Some(e) = self.agent.cfg.tts.clone() {
                    self.host.cancel.store(false, Ordering::Relaxed);
                    speech::say(&self.http, &*self.host, &ReplyOut::Laptop, &e, &self.agent.cfg.voice, &text);
                }
                return Ok(Next::Idle);
            }
            Job::EnrollStart => {
                self.takes.clear();
                self.emit(Out::Enrolled(0));
                return Ok(Next::Idle);
            }
            Job::Enroll(pcm) => {
                // A take counts only if it says the sentence on screen: coughs and other people talking
                // never advance the setup. The sentence is the prompt, which steers Whisper's spelling of
                // the wake word ("sora", not "semuanya"); non-voice noise never gets here (hub's voice gate).
                let line = enroll_lines(&self.agent.cfg.wake, "id")[self.takes.len().min(ENROLL_TAKES - 1)].clone();
                let heard = transcribe(&self.whisper, &self.http, &self.agent.cfg, &pcm, Some(&line))?;
                publish_heard();
                if !sora_core::text::said(&heard, &line) {
                    self.emit(Out::Log(format!("rekam suara: dengar \"{heard}\", bukan \"{line}\" → ulangi")));
                    return Ok(Next::Idle);
                }
                let e = self.speaker.as_mut().ok_or("model suara tidak termuat")?.embed(&pcm)?;
                self.takes.push(e);
                self.emit(Out::Enrolled(self.takes.len()));
                if self.takes.len() == ENROLL_TAKES {
                    let v = speaker::Voiceprint::enroll(&std::mem::take(&mut self.takes));
                    speaker::save_voiceprint(&v)?;
                    self.emit(Out::VoiceSaved);
                    self.emit(Out::Log(format!("suara pemilik tersimpan, ambang {:.2}", v.threshold)));
                    self.emit(Out::Voice(Some(v.threshold)));
                    self.voice = Some(v);
                }
                return Ok(Next::Idle);
            }
            Job::ForgetVoice => {
                speaker::forget_voiceprint();
                self.voice = None;
                self.emit(Out::Voice(None));
                return Ok(Next::Idle);
            }
            Job::SetVoiceprint(v) => {
                speaker::save_voiceprint(&v)?;
                self.takes.clear();
                self.emit(Out::Voice(Some(v.threshold)));
                self.voice = Some(v);
                return Ok(Next::Idle);
            }
            Job::SetThreshold(t) => {
                if let Some(v) = &mut self.voice {
                    v.threshold = t;
                    speaker::save_voiceprint(v)?;
                    self.emit(Out::VoiceSaved);
                    self.emit(Out::Voice(Some(t))); // the hub passes it on to the glasses
                }
                return Ok(Next::Idle);
            }
            Job::TrustOwner => {
                self.owner_ok_until = Some(Instant::now() + Duration::from_secs(20));
                self.emit(Out::Log("🔓 pemilik dipercaya (wake ONNX)".into()));
                return Ok(Next::Idle);
            }
            Job::Text { text, mark } => (text, mark),
            Job::Command { pcm, mark } => {
                let trusted = recently_verified(self.owner_ok_until, Instant::now());
                let pcm = if trusted {
                    self.emit(Out::Log("suara: pemilik sudah diverifikasi saat wake".into()));
                    pcm
                } else {
                    let Some(pcm) = self.owner_audio(pcm) else { return Ok(Next::Rejected) };
                    self.owner_ok_until = Some(Instant::now() + Duration::from_secs(20)); // as a verified wake
                    pcm
                };
                self.emit(Out::Status("activity.hearing".into()));
                let (whisper, http, cfg) = (&self.whisper, &self.http, &self.agent.cfg);
                let heard = hear_command(&mut |p, prompt| transcribe(whisper, http, cfg, p, prompt), &*self.host, cfg, &pcm)?;
                // The wake's trust skipped the voice check: a transcript Whisper itself doubts (made up on a
                // quiet room, or someone nearby) gets that check now, so the owner's mumbled words still pass.
                if trusted && unsure(*LAST_SCORE.lock().unwrap(), &pcm) && self.owner_audio(pcm).is_none() {
                    self.emit(Out::Log("🤔 Whisper ragu dan bukan suara pemilik: diabaikan".into()));
                    return Ok(Next::Listen { chime: false });
                }
                publish_heard();
                match heard {
                    Heard::WakeOnly => return Ok(Next::Listen { chime: true }),
                    Heard::Stop | Heard::NotWake => return Ok(Next::Listen { chime: false }),
                    Heard::Command(t) if sora_core::text::is_filler(&t) => {
                        self.emit(Out::Log("🤔 filler, tetap mendengarkan".into()));
                        return Ok(Next::Listen { chime: false });
                    }
                    Heard::Command(t) => {
                        self.emit(Out::Heard(t.clone()));
                        (t, mark)
                    }
                }
            }
            Job::Wake { pcm, mark } => {
                let Some(pcm) = self.owner_audio(pcm) else { return Ok(Next::Idle) };
                self.owner_ok_until = Some(Instant::now() + Duration::from_secs(20));
                let (whisper, http, cfg) = (&self.whisper, &self.http, &self.agent.cfg);
                let heard = hear_wake(&mut |p, prompt| transcribe(whisper, http, cfg, p, prompt), &*self.host, &cfg.wake, &pcm)?;
                if heard != Heard::NotWake {
                    publish_heard();
                }
                match heard {
                    Heard::NotWake | Heard::Stop => return Ok(Next::Idle),
                    Heard::WakeOnly => return Ok(Next::Listen { chime: true }),
                    Heard::Command(t) if sora_core::text::is_filler(&t) => {
                        self.emit(Out::Log("🤔 filler, tetap mendengarkan".into()));
                        return Ok(Next::Listen { chime: true });
                    }
                    Heard::Command(t) => {
                        self.emit(Out::Heard(t.clone()));
                        (t, mark)
                    }
                }
            }
        };
        *self.host.mark.lock().unwrap() = mark;
        let voice = if spoken { self.voice_on() } else { None };
        let out = if self.glasses.load(Ordering::Relaxed) { ReplyOut::Glasses(self.host.emit.clone()) } else { ReplyOut::Laptop };
        // The model's "let me check" line is spoken on its own thread while the tools run.
        let mut interim: Option<std::thread::JoinHandle<()>> = None;
        let (http, host) = (self.http.clone(), self.host.clone());
        let tts_voice = self.agent.cfg.voice.clone();
        MEDIA_STARTED.store(false, Ordering::SeqCst);
        let reply = self.agent.ask(&self.http, &*self.host, text, &mut |line: &str| {
            if let (Some(e), None) = (&voice, &interim) {
                let (http, host, e, v, line) = (http.clone(), host.clone(), e.clone(), tts_voice.clone(), line.to_string());
                let out = out.clone();
                interim = Some(std::thread::spawn(move || speech::say(&http, &*host, &out, &e, &v, &line)));
            }
        })?;
        if let Some(h) = interim {
            let _ = h.join(); // finish "sebentar, aku cek dulu" before the answer starts
        }
        if reply.is_some() {
            self.emit(Out::Saved(self.agent.saved_reply().unwrap_or_default()));
        }
        if let (Some(reply), Some(e)) = (reply, &voice) {
            if !self.host.cancelled() && !MEDIA_STARTED.load(Ordering::SeqCst) {
                self.emit(Out::Status("activity.speaking".into()));
                speech::say(&self.http, &*self.host, &out, e, &self.agent.cfg.voice, &reply);
            }
        }
        if self.host.cancelled() {
            self.emit(Out::Tool("⏹ dihentikan".into()));
        }
        self.agent.save_session(&self.http, &*self.host);
        if self.agent.ended {
            self.emit(Out::Log("👋 percakapan selesai".into()));
            return Ok(Next::Idle);
        }
        Ok(Next::Listen { chime: false })
    }

    /// The owner's speech in `pcm`, checked per 1.5 s part so another voice in the same breath is cut
    /// out before transcription (a whole-utterance score let mixed speech through). None = nothing of
    /// the owner's. Without an enrolled voiceprint everything passes. Runs before STT, so strangers'
    /// speech costs ~0.2 s and never leaves the PC.
    fn owner_audio(&mut self, pcm: Vec<i16>) -> Option<Vec<i16>> {
        let (Some(v), Some(s)) = (&self.voice, self.speaker.as_mut()) else { return Some(pcm) };
        let (keep, scores) = s.owner_parts(&pcm, v);
        let sc: Vec<String> = scores.iter().map(|x| format!("{x:.2}")).collect();
        let kept = scores.iter().filter(|&&x| x >= v.threshold).count();
        self.emit(Out::Log(format!("suara: skor [{}] (ambang {:.2}) → {kept}/{} bagian pemilik", sc.join(" "), v.threshold, scores.len())));
        (!keep.is_empty()).then_some(keep)
    }

    fn load_whisper(&mut self, path: &str) -> Result<(), String> {
        self.emit(Out::Status("activity.loading_whisper".into()));
        let w = WhisperContext::new_with_params(path, WhisperContextParameters::default()).map_err(|e| format!("Whisper gagal dimuat: {e}"))?;
        self.whisper = Some(w);
        Ok(())
    }
}

/// Whisper's (no_speech_prob, avg_logprob) for the latest API transcript; None from whisper.cpp.
static LAST_SCORE: Mutex<Option<(f32, f32)>> = Mutex::new(None);

/// Measured (sora-utt/log.tsv, laptop mic): the owner's clear commands -0.16..-0.21, people talking nearby
/// -0.3..-0.5, made-up text ("Terima kasih.", "kita tarahnya mau nuuh") -0.55..-1.35. no_speech_prob stayed
/// under 0.2 for all of them, so it can't tell. Loudest 100 ms RMS: the owner's commands 3157..4643, "Terima
/// kasih." made up on a near-silent clip 887..1595 (its logprob -0.41 passed). Doubt only adds the local voice
/// check, so a quiet owner (or the glasses' mic, not measured) still gets through.
fn unsure(score: Option<(f32, f32)>, pcm: &[i16]) -> bool {
    let loudest = pcm.chunks(1600).map(|c| (c.iter().map(|&v| (v as f32).powi(2)).sum::<f32>() / c.len() as f32).sqrt()).fold(0.0, f32::max);
    loudest < 2000.0 || score.is_some_and(|(_, logprob)| logprob < -0.5)
}

/// The owner's verdict from the wake still stands for their follow-up commands.
fn recently_verified(until: Option<Instant>, now: Instant) -> bool {
    until.is_some_and(|t| now < t)
}

/// Latest speech-to-text result, whatever it was for (wake, command, voice setup), for the UI.
pub static LAST_HEARD: std::sync::Mutex<String> = std::sync::Mutex::new(String::new());
/// Which utterance `LAST_HEARD` belongs to: bumped by the hub when speech starts, so the UI animates a
/// new utterance in.
pub static HEARD_SEQ: std::sync::atomic::AtomicU32 = std::sync::atomic::AtomicU32::new(0);
/// Set by the hub when speech starts; the first text written after it takes a new `HEARD_SEQ`, so the
/// previous transcript stays up until the new one has words to replace it with.
pub static NEW_UTTERANCE: AtomicBool = AtomicBool::new(false);

/// The latest transcript, held back until the worker knows it was meant for Sora (wake word, a command
/// while listening, a setup take): someone talking nearby must not show up on screen.
static PENDING_HEARD: Mutex<String> = Mutex::new(String::new());

fn publish_heard() {
    set_heard(PENDING_HEARD.lock().unwrap().clone());
}

fn set_heard(text: String) {
    let mut g = LAST_HEARD.lock().unwrap();
    if NEW_UTTERANCE.swap(false, Ordering::SeqCst) {
        HEARD_SEQ.fetch_add(1, Ordering::SeqCst);
    }
    *g = text;
}

/// Saves what was sent to speech-to-text (WAV + transcript) in the temp dir, so recognition errors can
/// be replayed and measured (`cargo run --example stt_ab`). shortcut: last 40 only, drop once STT is settled.
fn keep_utterance(pcm: &[i16], prompt: Option<&str>, heard: &str, score: Option<(f32, f32)>, lang: &str) {
    let dir = std::env::temp_dir().join("sora-utt");
    let _ = std::fs::create_dir_all(&dir);
    let ms = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.as_millis());
    let wav = protocol::wav(&pcm.iter().flat_map(|s| s.to_le_bytes()).collect::<Vec<u8>>());
    let _ = std::fs::write(dir.join(format!("{ms}.wav")), wav);
    let _ = std::fs::write(dir.join(format!("{ms}.txt")), heard);
    // Level of the clip (100 ms RMS: quietest 10% = noise floor, loudest = voice), to tell bad audio from bad STT.
    let mut rms: Vec<f32> = pcm.chunks(1600).map(|c| (c.iter().map(|&v| (v as f32).powi(2)).sum::<f32>() / c.len() as f32).sqrt()).collect();
    rms.sort_by(f32::total_cmp);
    let (floor, peak) = (rms.get(rms.len() / 10).copied().unwrap_or(0.0), rms.last().copied().unwrap_or(0.0));
    let line = format!(
        "{ms}\t{:.1}s\tfloor {floor:.0}\tpeak {peak:.0}\tsnr {:.1}x\tlang {lang}\tnospeech {}\tprompt {}\t{heard}",
        pcm.len() as f32 / 16_000.0,
        peak / floor.max(1.0),
        score.map_or("-".into(), |(n, l)| format!("{n:.2} logprob {l:.2}")),
        prompt.unwrap_or("-"),
    );
    eprintln!("STT {line}");
    use std::io::Write;
    if let Ok(mut f) = std::fs::OpenOptions::new().create(true).append(true).open(dir.join("log.tsv")) {
        let _ = writeln!(f, "{line}");
    }
    let mut old: Vec<_> = std::fs::read_dir(&dir).into_iter().flatten().flatten().map(|e| e.path()).collect();
    old.sort();
    old.retain(|p| p.extension().is_some_and(|e| e != "tsv"));
    for p in old.iter().rev().skip(80) {
        let _ = std::fs::remove_file(p);
    }
}

/// Speech-to-text: the configured API, or whisper.cpp on this PC (`STT_PROVIDER=LOCAL`).
fn transcribe(whisper: &Option<WhisperContext>, http: &UreqHttp, cfg: &Config, pcm: &[i16], prompt: Option<&str>) -> Result<String, String> {
    if let Stt::Api(e) = &cfg.stt {
        let t = speech::transcribe_scored(http, e, pcm, prompt);
        let (score, lang) = t.as_ref().map_or((None, ""), |(_, s, l)| (*s, l.as_str()));
        *LAST_SCORE.lock().unwrap() = score;
        keep_utterance(pcm, prompt, t.as_ref().map_or("<error>", |(h, ..)| h.as_str()), score, lang);
        let t = t.map(|(h, ..)| h);
        if let Ok(h) = &t {
            *PENDING_HEARD.lock().unwrap() = h.clone();
        }
        return t;
    }
    whisper_text(whisper.as_ref().ok_or("model Whisper belum termuat")?, pcm, prompt)
}

/// whisper.cpp on this PC.
fn whisper_text(w: &WhisperContext, pcm: &[i16], prompt: Option<&str>) -> Result<String, String> {
    let mut state = w.create_state().map_err(|e| e.to_string())?;
    let mut p = FullParams::new(SamplingStrategy::Greedy { best_of: 1 });
    p.set_language(Some("auto")); // listen raw: forcing a language makes Whisper translate
    p.set_n_threads(std::thread::available_parallelism().map_or(4, |n| n.get()) as i32);
    p.set_print_progress(false);
    p.set_print_realtime(false);
    p.set_print_special(false);
    p.set_print_timestamps(false);
    if let Some(t) = prompt {
        p.set_initial_prompt(t);
    }
    let audio: Vec<f32> = pcm.iter().map(|&s| s as f32 / 32768.0).collect();
    // Encoder sized to the clip (50 frames/s + margin) instead of a fixed 30 s window: ~3x faster,
    // same text on our recordings.
    p.set_audio_ctx(((audio.len() as f32 / protocol::MIC_RATE as f32 * 50.0) as i32 + 64).min(1500));
    state.full(p, &audio).map_err(|e| format!("Whisper: {e}"))?;
    let text: String = state.as_iter().filter_map(|s| s.to_str_lossy().ok().map(|t| t.into_owned())).collect();
    Ok(text.trim().to_string())
}

#[cfg(test)]
mod speak_level_tests {
    use super::*;

    #[test]
    fn level_follows_the_play_clock() {
        spoken_reset();
        let now = Instant::now();
        SPOKEN.lock().unwrap().1.extend([(now, 0.8), (now + Duration::from_millis(50), 0.4), (now + Duration::from_millis(500), 0.9)]);
        assert!((speak_level() - 0.8).abs() < 1e-6); // the block playing now
        std::thread::sleep(Duration::from_millis(60));
        assert!((speak_level() - 0.4).abs() < 1e-6);
        std::thread::sleep(Duration::from_millis(60));
        assert_eq!(speak_level(), 0.0); // gap before the next block: silent, not ahead of time
        spoken_reset();
    }
}


#[cfg(test)]
mod owner_trust {
    use super::recently_verified;
    use std::time::{Duration, Instant};

    #[test]
    fn follow_up_skips_the_owner_check_only_inside_the_window() {
        let now = Instant::now();
        assert!(!recently_verified(None, now));
        assert!(recently_verified(Some(now + Duration::from_secs(20)), now));
        assert!(recently_verified(Some(now + Duration::from_secs(1)), now));
        assert!(!recently_verified(Some(now), now));
    }
}

#[cfg(test)]
mod laptop_url_tests {
    use super::laptop_url;

    #[test]
    fn youtube_keywords_open_youtube_not_google() {
        assert_eq!(laptop_url("youtube review iphone 8"), "https://www.youtube.com/results?search_query=review+iphone+8");
        assert_eq!(laptop_url("review iPhone 18R di YouTube"), "https://www.youtube.com/results?search_query=review+iPhone+18R");
        assert_eq!(laptop_url("youtube"), "https://www.youtube.com");
        assert_eq!(laptop_url("cuaca nganjuk"), "https://www.google.com/search?q=cuaca+nganjuk");
        assert_eq!(laptop_url("https://x.y/a"), "https://x.y/a");
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn unsure_only_below_the_measured_gap() {
        let (loud, quiet) = (vec![4000i16; 16_000], vec![900i16; 16_000]);
        assert!(!super::unsure(Some((0.15, -0.18)), &loud)); // "Hai Sora", clear
        assert!(super::unsure(Some((0.10, -0.84)), &loud)); // "Terima kasih." made up
        assert!(super::unsure(Some((0.16, -0.41)), &quiet)); // "Terima kasih." on a near-silent clip
        assert!(!super::unsure(None, &loud)); // whisper.cpp gives no score: loudness alone
    }
}
