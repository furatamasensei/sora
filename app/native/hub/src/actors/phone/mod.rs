//! Sora on the phone, the same assistant the desktop runs: its own mic and speaker (AAudio), wake word,
//! owner voice check (the WeSpeaker model through tract), mandatory voice setup, STT, the agent, spoken
//! replies, and a `PhoneView` for the UI ~10×/s. It listens while the app is in front (voice mode, the
//! assistant card or the voice setup), and shares "hey sora" with the laptop over the LAN.
use crate::signals::{AssistScreen, ChatSend, PhoneCommand, PhonePlay, PhoneView, VoiceprintSaved};
use rinf::{DartSignal, DartSignalBinary, RustSignal};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::mpsc::{channel, Receiver, Sender};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::{Duration, Instant};
use sora_core::agent::{hear_command, hear_wake, Heard};
use sora_core::ureq_http::UreqHttp;
use sora_core::vad::{Utterance, Vad};
use sora_core::voice::{enroll_lines, Tract, Voiceprint, ENROLL_TAKES};
use sora_core::{speech, Agent, Stt};

mod audio;
mod chat;
mod host;
mod live;
mod view;
mod owner_voice;
use view::{log, logcat, set_heard, snapshot, with_view};
use owner_voice::{enroll_take, owner_audio, owner_follow_up};
use host::{PhoneHost};
use audio::{chime, level, play, speak_level};

const MODEL: &[u8] = include_bytes!("../../../../../../app/assets/models/wespeaker_en_voxceleb_resnet34.onnx");
const LISTEN_FOR: Duration = Duration::from_secs(8);
/// The conversation stays open this long after Sora's last reply, no wake word needed (like ChatGPT's voice mode).
/// It also closes on "udah"/"stop", on "makasih", and after an hour (`Agent`).
const FOLLOW_UP_FOR: Duration = Duration::from_secs(300);
/// Background level (frame RMS) over which music or noise is playing; a quiet room sits far under it.
const LOUD_BACKGROUND: f32 = 600.0;
const CHUNK: usize = sora_core::pcm::MIC_RATE as usize / 10; // 100 ms

/// Voice mode in the app's chat (the mic button): the mic is open and Sora listens without a wake word. Off (text
/// mode, the chat's default) the phone never listens, not even for "hai Sora".
static VOICE: AtomicBool = AtomicBool::new(false);
/// The owner spoke over the reply: what `PhoneHost::cancelled` reports, so the agent and the speech stop.
static CANCEL: AtomicBool = AtomicBool::new(false);
/// The app is on screen. This phone's hotword DSP can't share the mic (concurrentCapture: false), so any
/// open mic stream switches "Ok Google" off: the mic is held only while the app is in front.
static FRONT: AtomicBool = AtomicBool::new(true);
/// The assistant card (system gesture) is open: the mic is on whatever is in front or linked.
pub(super) static ASSIST: AtomicBool = AtomicBool::new(false);
/// The screen the card opened on, while it is open: (jpeg, visible text, link).
pub(super) static SCREEN: Mutex<Option<(Vec<u8>, String, String)>> = Mutex::new(None);
static SPEAK: AtomicBool = AtomicBool::new(true);
/// Bumped by each `PhonePlay`: a clip still playing stops once it no longer matches.
static PLAY_GEN: AtomicU32 = AtomicU32::new(0);
/// Reply loudness (f32 bits) and when it was last set.
static SPEAK_LEVEL: Mutex<(f32, Option<Instant>)> = Mutex::new((0.0, None));
static VIEW: Mutex<Option<PhoneView>> = Mutex::new(None);
static TOOL_TX: OnceLock<Mutex<Sender<(u32, bool, String)>>> = OnceLock::new();
/// The voice model, loaded once in the background (a few seconds).
static MODEL_READY: OnceLock<Mutex<Tract>> = OnceLock::new();

/// What the UI asks of the brain thread (it picks them up between mic chunks).
enum Cmd {
    StartEnroll,
    ForgetVoice,
    SetThreshold(f32),
    SetVoiceprint(String),
    Session(String),
    /// The assistant card opened: listen now, no wake word.
    AssistOpen,
    /// Typed in the card or the chat: a command without STT, answered silently.
    Typed(String),
    /// A photo or file for the next typed message.
    Attach(String, String, Vec<u8>),
    /// The card closed: the app's conversation comes back.
    AssistClose,
    /// Chat: a new empty conversation / continue a stored one / voice mode / read a reply aloud.
    NewSession,
    OpenSession(String),
    /// (on, Live token, Live model); an empty token = the existing pipeline.
    Voice(bool, String, String),
    Speak(String),
}

pub fn start() {
    // a panic on a worker thread otherwise vanishes on Android (stderr goes nowhere)
    std::panic::set_hook(Box::new(|i| logcat(&format!("PANIC {i}"))));
    let (cmd_tx, cmd_rx) = channel::<Cmd>();
    let send_tx = cmd_tx.clone();
    let (tool_tx, tool_rx) = channel();
    // a Dart hot restart runs start() again in the same process: the new brain gets the tool results
    match TOOL_TX.get() {
        Some(t) => *t.lock().unwrap_or_else(|e| e.into_inner()) = tool_tx,
        None => {
            let _ = TOOL_TX.set(Mutex::new(tool_tx));
        }
    }
    std::thread::spawn(|| match Tract::load(MODEL) {
        Ok(t) => {
            let _ = MODEL_READY.set(Mutex::new(t));
        }
        Err(e) => log(e),
    });
    tokio::spawn(async move {
        let r = PhoneCommand::get_dart_signal_receiver();
        let (mut brain, mut tool_rx) = (None::<std::thread::JoinHandle<()>>, Some(tool_rx));
        let mut cmd_rx = Some(cmd_rx);
        while let Some(p) = r.recv().await {
            match p.message {
                PhoneCommand::Start { env, tools } => {
                    if brain.as_ref().is_some_and(|b| !b.is_finished()) {
                        continue; // one brain per app run
                    }
                    let (Some(t), Some(c)) = (tool_rx.take(), cmd_rx.take()) else { continue };
                    brain = Some(std::thread::spawn(move || {
                        if let Err(e) = run(env, &tools, t, c) {
                            log(format!("Sora di HP berhenti: {e}"));
                            with_view(|v| v.listen = "idle".into());
                        }
                    }));
                }
                PhoneCommand::Type { text } => {
                    let _ = cmd_tx.send(Cmd::Typed(text));
                }
                PhoneCommand::Front { on } => {
                    FRONT.store(on, Ordering::SeqCst);
                    if !on && VOICE.load(Ordering::SeqCst) {
                        let _ = cmd_tx.send(Cmd::Voice(false, String::new(), String::new())); // leaving the app ends voice mode
                    }
                }
                PhoneCommand::NewSession => {
                    let _ = cmd_tx.send(Cmd::NewSession);
                }
                PhoneCommand::OpenSession { id } => {
                    let _ = cmd_tx.send(Cmd::OpenSession(id));
                }
                PhoneCommand::Voice { on, live_token, live_model } => {
                    let _ = cmd_tx.send(Cmd::Voice(on, live_token, live_model));
                }
                PhoneCommand::Speak { text } => {
                    let _ = cmd_tx.send(Cmd::Speak(text));
                }
                PhoneCommand::Stop => CANCEL.store(true, Ordering::SeqCst),
                PhoneCommand::Assist { on } => {
                    ASSIST.store(on, Ordering::SeqCst);
                    if on {
                        let _ = cmd_tx.send(Cmd::AssistOpen);
                    } else {
                        *SCREEN.lock().unwrap_or_else(|e| e.into_inner()) = None; // the screen leaves with the card
                        // closing the card stops Sora mid-answer (seen: she kept talking after it closed)
                        CANCEL.store(true, Ordering::SeqCst);
                        let _ = cmd_tx.send(Cmd::AssistClose);
                    }
                    log(if on { "📱 kartu asisten dibuka" } else { "📱 kartu asisten ditutup" });
                }
                PhoneCommand::ToolResult { id, ok, text } => {
                    if let Some(tx) = TOOL_TX.get().and_then(|t| t.lock().ok()) {
                        let _ = tx.send((id, ok, text));
                    }
                }
                PhoneCommand::StartEnroll => {
                    let _ = cmd_tx.send(Cmd::StartEnroll);
                }
                PhoneCommand::ForgetVoice => {
                    let _ = cmd_tx.send(Cmd::ForgetVoice);
                }
                PhoneCommand::Session { token } => {
                    let _ = cmd_tx.send(Cmd::Session(token));
                }
                PhoneCommand::SetThreshold { value } => {
                    let _ = cmd_tx.send(Cmd::SetThreshold(value));
                }
                PhoneCommand::SetVoiceprint { json } => {
                    let _ = cmd_tx.send(Cmd::SetVoiceprint(json));
                }
                PhoneCommand::SetSpeak { on } => {
                    SPEAK.store(on, Ordering::SeqCst);
                    with_view(|v| v.speak = on);
                }
            }
        }
    });
    // a chat message with an attachment: both through the same queue, so the file is there before the words
    tokio::spawn(async move {
        let r = ChatSend::get_dart_signal_receiver();
        while let Some(p) = r.recv().await {
            let s = p.message;
            if !s.name.is_empty() {
                let _ = send_tx.send(Cmd::Attach(s.name, s.mime, p.binary));
            }
            let _ = send_tx.send(Cmd::Typed(s.text));
        }
    });
    tokio::spawn(async {
        let r = AssistScreen::get_dart_signal_receiver();
        while let Some(p) = r.recv().await {
            let s = p.message;
            *SCREEN.lock().unwrap_or_else(|e| e.into_inner()) = Some((p.binary, s.text, s.url));
        }
    });
    tokio::spawn(async {
        let r = PhonePlay::get_dart_signal_receiver();
        while let Some(p) = r.recv().await {
            let id = PLAY_GEN.fetch_add(1, Ordering::SeqCst) + 1;
            with_view(|_| {}); // onboarding runs before Sora starts: the view (and the orb's level) must exist
            if !p.binary.is_empty() {
                std::thread::spawn(move || play(&p.binary, id));
            }
        }
    });
    // The view, ~10×/s: the reply's loudness changes every frame while it plays.
    tokio::spawn(async {
        loop {
            tokio::time::sleep(Duration::from_millis(100)).await;
            let v = VIEW.lock().ok().and_then(|g| g.as_ref().map(snapshot));
            if let Some(mut v) = v {
                v.speak_level = speak_level();
                v.send_signal_to_dart();
            }
        }
    });
}

/// The app's private files dir (/data/data/<package>/files), without JNI: the package is the process name.
fn data_dir() -> PathBuf {
    let cmd = std::fs::read("/proc/self/cmdline").unwrap_or_default();
    let name = String::from_utf8_lossy(cmd.split(|&b| b == 0).next().unwrap_or_default()).to_string();
    let pkg = name.split(':').next().unwrap_or_default();
    let d = if pkg.contains('.') { PathBuf::from(format!("/data/data/{pkg}/files")) } else { std::env::temp_dir().join("sora-phone") };
    let _ = std::fs::create_dir_all(&d);
    d
}

fn env_var<'a>(env: &'a str, key: &str) -> Option<&'a str> {
    env.lines().filter_map(|l| l.split_once('=')).find(|(k, _)| k.trim() == key).map(|(_, v)| v.trim().trim_matches('"'))
}

/// A transcript that is Sora's own last reply (her voice leaking past the echo canceller).
const ECHO: &str = "gema balasan sendiri";

#[derive(Clone, Copy, PartialEq)]
enum Listen {
    Idle,
    Awake(Instant),
}

/// Provider settings without secrets; the keys are the session token the app passes in `Start`.
const BUILT_ENV: &str = include_str!("../../../phone.env");

fn run(env: String, tools: &str, tool_rx: Receiver<(u32, bool, String)>, cmd_rx: Receiver<Cmd>) -> Result<(), String> {
    let dir = data_dir();
    let _ = std::fs::remove_file(dir.join("sora.env")); // an older build kept pasted API keys here
    // the app's language at start (the voice-setup lines); shortcut: a language switched later shows on the next start
    let lang = env.lines().rev().find_map(|l| l.strip_prefix("APP_LANG=")).unwrap_or("id").to_string();
    let env = format!("{}\n{env}", sora_core::pairing::on_server(BUILT_ENV)); // later lines win: the session's keys
    let cfg = match sora_core::parse_config(&env) {
        Ok(c) => c,
        Err(m) => {
            with_view(|v| v.ai_missing = m.clone());
            return Err(format!("pengaturan kurang: {}", m.join(", ")));
        }
    };
    let Stt::Api(mut stt_ep) = cfg.stt.clone() else { return Err("STT di HP harus lewat API (mis. GROQ), bukan LOCAL".into()) };
    let vp_path = dir.join("voiceprint.json");
    let mut vp = std::fs::read_to_string(&vp_path).ok().and_then(|j| Voiceprint::from_json(&j));
    with_view(|v| {
        v.ai_missing.clear();
        v.wake = cfg.wake.clone();
        v.providers = format!(
            "LLM: {} · {}  |  STT: {} · {}  |  TTS: {}",
            cfg.llm.provider,
            cfg.llm.model,
            stt_ep.provider,
            stt_ep.model,
            cfg.tts.as_ref().map_or("NONE".into(), |e| format!("{} · {}", e.provider, e.model))
        );
        v.has_tts = cfg.tts.is_some();
        v.voice = vp.as_ref().map_or(-1.0, |p| p.threshold);
    });
    let tz = ((env_var(&env, "TZ_OFFSET").and_then(|v| v.parse::<f32>().ok()).unwrap_or(7.0) * 3600.0) as i32, env_var(&env, "TZ_NAME").unwrap_or("WIB").to_string());
    let host = PhoneHost { dir, tools: serde_json::from_str(tools).unwrap_or_default(), tool_rx: Mutex::new(tool_rx), next_tool: AtomicU32::new(0), tz, place: Default::default() };
    let http = UreqHttp::new();
    let mut agent = Agent::new(cfg);
    agent.expires = false; // the chat keeps its conversation until the user starts a new one
    agent.rich_ui = true; // the app's chat draws UI blocks; off while the assistant card holds its own talk
    // the app's conversation while the assistant card holds its own talk
    let mut aside: Option<sora_core::agent::Conversation> = None;
    let mut mic: Option<audio::Mic> = None;
    let out = audio::Out;
    let lan = sora_core::claim::Lan::start("hp").map_err(log).ok();
    let (mut vad, mut listen, mut ear) = (Vad::default(), Listen::Idle, None);
    // RNNoise's voice probability tells the VAD speech from music and noise; its cleaned audio is not used
    let mut den = sora_core::denoise::Denoiser::default();
    // the loudest and most voice-like moment of the current listening window, logged when it ends with nothing heard
    let (mut peak_p, mut peak_rms) = (0f32, 0f32);
    // Like the desktop: no voiceprint yet = the voice setup comes first.
    let mut enroll: Option<Vec<Vec<f32>>> = vp.is_none().then(Vec::new);
    let heard_seq = Arc::new(AtomicU32::new(0));
    let mut pending: Option<Utterance> = None;
    // the owner's voice was verified (wake or follow-up) until then: see barge::trusted_follow_up
    let mut owner_until: Option<Instant> = None;
    let mut typed: Option<String> = None;
    let mut live: Option<live::Live> = None;
    loop {
        loop {
            let c = match cmd_rx.try_recv() {
                Ok(c) => c,
                Err(std::sync::mpsc::TryRecvError::Empty) => break,
                // the app's side is gone (a Dart hot restart restarts the hub's tasks, not this thread): end, closing
                // the mic, or every restart left another brain listening on its own mic beside the new one
                Err(std::sync::mpsc::TryRecvError::Disconnected) => {
                    log("Sora di HP: aplikasi dimulai ulang, otak lama berhenti");
                    return Ok(());
                }
            };
            match c {
                Cmd::StartEnroll => enroll = Some(vec![]),
                Cmd::Typed(t) => typed = Some(t),
                Cmd::Attach(name, mime, bytes) => agent.attach(&name, &mime, bytes),
                // the gesture is the owner's own act: listen now (no wake word), their voice trusted for a while
                Cmd::AssistOpen => {
                    // each card is its own talk; the app's conversation waits aside, untouched
                    agent.rich_ui = false;
                    if aside.is_none() {
                        aside = Some(agent.take_conversation());
                        log("🆕 percakapan baru (kartu asisten)");
                    }
                    listen = Listen::Awake(Instant::now() + LISTEN_FOR);
                    owner_until = Some(Instant::now() + crate::actors::barge::OWNER_TRUST);
                }
                Cmd::AssistClose => {
                    if let Some(c) = aside.take() {
                        agent.save_session(&http, &host);
                        agent.put_conversation(c);
                        agent.rich_ui = true;
                        listen = Listen::Idle;
                    }
                }
                Cmd::NewSession => {
                    agent.reset();
                    chat::session(agent.session_id(), &serde_json::json!([]));
                }
                Cmd::OpenSession(id) => match sora_core::sessions::load(&agent.cfg, &http, &id) {
                    Ok(s) => {
                        agent.open(&id, s.started, s.title.clone(), &s.turns);
                        chat::session(&id, &serde_json::Value::Array(s.turns));
                        if let Some(t) = &s.title {
                            chat::title(t);
                        }
                    }
                    Err(e) => log(format!("⚠ buka percakapan: {e}")),
                },
                Cmd::Voice(on, token, model) => {
                    live = None; // closes the previous session
                    VOICE.store(on, Ordering::SeqCst);
                    // the tap is the owner's own act, like the card: listen now, their voice trusted for a while
                    listen = if on { Listen::Awake(Instant::now() + LISTEN_FOR) } else { Listen::Idle };
                    if on {
                        owner_until = Some(Instant::now() + crate::actors::barge::OWNER_TRUST);
                    }
                    chat::mode(on);
                    if on && !token.is_empty() {
                        match live::Live::start(&token, &model) {
                            Ok(l) => live = Some(l),
                            Err(e) => log(format!("⚠ Gemini Live: {e}, pakai suara biasa")),
                        }
                    }
                }
                Cmd::Speak(text) => {
                    if let Some(e) = agent.cfg.tts.clone() {
                        CANCEL.store(false, Ordering::SeqCst);
                        speech::say(&http, &host, &out, &e, &agent.cfg.voice, &text);
                    }
                }
                Cmd::Session(t) => {
                    // signed in again: every provider call carries the new session token
                    agent.cfg.llm.key = t.clone();
                    stt_ep.key = t.clone();
                    if let Some(e) = agent.cfg.tts.as_mut() {
                        e.key = t.clone();
                    }
                    agent.cfg.tavily = t;
                    with_view(|v| v.signed_out = false);
                }
                Cmd::ForgetVoice => {
                    let _ = std::fs::remove_file(&vp_path);
                    vp = None;
                    enroll = Some(vec![]);
                    VoiceprintSaved { json: String::new() }.send_signal_to_dart();
                }
                Cmd::SetThreshold(t) => {
                    if let Some(p) = vp.as_mut() {
                        p.threshold = t;
                        let _ = std::fs::write(&vp_path, p.to_json());
                        VoiceprintSaved { json: p.to_json() }.send_signal_to_dart();
                    }
                }
                // from the account: no VoiceprintSaved back (it is already there)
                Cmd::SetVoiceprint(json) => match Voiceprint::from_json(&json) {
                    Some(p) => {
                        let _ = std::fs::write(&vp_path, p.to_json());
                        vp = Some(p);
                        enroll = None;
                    }
                    None => log("voiceprint dari akun rusak"),
                },
            }
            with_view(|v| v.voice = vp.as_ref().map_or(-1.0, |p| p.threshold));
        }
        // typed or tapped (a plan's Konfirmasi): the owner's own words (no STT, no voice check), answered on screen, and
        // spoken too while voice mode is on (seen: a plan confirmed in voice mode was answered silently)
        if let Some(text) = typed.take().map(|t| t.trim().to_string()).filter(|t| !t.is_empty()) {
            CANCEL.store(false, Ordering::SeqCst);
            listen = answer(&mut agent, &host, &http, &out, text, &heard_seq, VOICE.load(Ordering::SeqCst) && live.is_none()).unwrap_or_else(|e| {
                log(format!("⚠ {e}"));
                Listen::Idle
            });
            with_view(|v| (v.listen, v.activity) = (if matches!(listen, Listen::Awake(_)) { "awake" } else { "idle" }.into(), String::new()));
            if let Some(m) = mic.as_mut() {
                m.drain();
            }
            vad = Vad::default();
            continue;
        }
        let step = enroll.as_ref().map(|e| e.len());
        let lines = enroll_lines(&agent.cfg.wake, &lang);
        with_view(|v| {
            v.enroll_step = step.map_or(0, |n| n as u32 + 1);
            v.enroll_line = step.map_or(String::new(), |n| lines[n.min(ENROLL_TAKES - 1)].clone());
        });
        let on = crate::actors::barge::ear_on(FRONT.load(Ordering::SeqCst), VOICE.load(Ordering::SeqCst), enroll.is_some(), ASSIST.load(Ordering::SeqCst));
        if ear != Some(on) {
            ear = Some(on);
            log(if on { "🎙 HP mendengarkan" } else { "🎙 mic HP mati (mode teks)" });
        }
        let peers = lan.as_ref().map(|l| l.devices()).unwrap_or_default();
        with_view(|v| v.lan_peers = peers);
        if !on {
            mic = None; // closed, not just ignored: an open stream alone blocks other apps' hotword
            (vad, listen) = (Vad::default(), Listen::Idle);
            with_view(|v| (v.listen, v.mic_level, v.mic_speaking) = ("idle".into(), 0.0, false));
            std::thread::sleep(Duration::from_millis(100));
            continue;
        }
        let m = match &mut mic {
            Some(m) => m,
            None => match audio::Mic::open() {
                Ok(m) => mic.insert(m),
                Err(e) => {
                    // no mic permission (the brain runs without it for typed chat): voice mode ends, the brain stays
                    log(format!("🎙 mic HP tidak bisa dibuka: {e}"));
                    end_voice();
                    std::thread::sleep(Duration::from_secs(1));
                    continue;
                }
            },
        };
        let chunk = m.read(CHUNK)?;
        if let Some(l) = &lan {
            l.tick();
        }
        // a Live session hears the mic itself: no VAD, owner check, STT or answer while it runs
        if let Some(l) = live.as_mut() {
            match l.step(&chunk, &agent.cfg, agent.session_id(), host.tz.0 / 60) {
                live::Step::Open => continue,
                live::Step::Fallback(e) => {
                    log(format!("⚠ Gemini Live gagal dibuka: {e}, pakai suara biasa"));
                    live = None;
                }
                live::Step::Ended(e) => {
                    log(format!("Gemini Live berakhir: {e}"));
                    live = None;
                    listen = Listen::Idle;
                    end_voice(); // the same way voice-off leaves: mode event to the app, mic closed next round
                    continue;
                }
            }
        }
        if let Listen::Awake(t) = listen {
            if vad.speaking() {
                listen = Listen::Awake(t.max(Instant::now() + LISTEN_FOR));
            } else if Instant::now() > t {
                listen = Listen::Idle;
                log(format!("🎙 tidak ada ucapan: suara maks {peak_p:.2}, rms maks {peak_rms:.0}, latar {:.0}", vad.background()));
                (peak_p, peak_rms) = (0.0, 0.0);
                end_voice(); // silence until the window ran out ends voice mode
            }
        }
        let noise = vad.noise();
        let mut done = vec![];
        for slice in chunk.chunks(320) {
            den.push(slice);
            vad.set_voice(den.voice);
            peak_p = peak_p.max(den.voice);
            peak_rms = peak_rms.max((slice.iter().map(|&x| (x as f32).powi(2)).sum::<f32>() / slice.len().max(1) as f32).sqrt());
            done.extend(vad.push(slice));
        }
        let (lv, sp) = (level(&chunk), vad.speaking());
        let awake = matches!(listen, Listen::Awake(_));
        with_view(|v| {
            (v.mic_level, v.mic_speaking) = (lv, sp);
            v.listen = if awake { "awake".into() } else { "idle".into() };
        });
        // The words that cut Sora off come first: no claim (this phone was answering). They still pass the owner check
        // below: the cut itself is only the VAD, and Sora's own reply leaking past the echo canceller cut her off, was
        // transcribed as a garbled "command" (Czech-sounding), answered, and heard again: a loop.
        let cut_in = pending.take();
        let trusted = cut_in.is_some();
        for u in cut_in.into_iter().chain(done) {
            if let Some(takes) = enroll.as_mut() {
                match enroll_take(&http, &stt_ep, &lines[takes.len().min(ENROLL_TAKES - 1)], &u.pcm, &heard_seq) {
                    Ok(e) => {
                        takes.push(e);
                        with_view(|v| v.enroll_error.clear());
                    }
                    Err((code, e)) => {
                        log(e);
                        with_view(|v| v.enroll_error = code.into());
                    }
                }
                if takes.len() == ENROLL_TAKES {
                    let p = Voiceprint::enroll(takes);
                    let _ = std::fs::write(&vp_path, p.to_json());
                    VoiceprintSaved { json: p.to_json() }.send_signal_to_dart();
                    log(format!("suara pemilik tersimpan, ambang {:.2}", p.threshold));
                    with_view(|v| v.voice = p.threshold);
                    vp = Some(p);
                    enroll = None;
                }
                m.drain();
                vad = Vad::default();
                continue;
            }
            // music, white noise: not a human voice, so it never reaches STT (it came back as "hai hai hai ...")
            let share = sora_core::denoise::voice_share(&u.pcm);
            if share < 0.35 {
                log(format!("🔇 diabaikan: bukan suara orang ({:.0}% suara)", share * 100.0));
                continue;
            }
            // The laptop may have heard it too: the nearest one answers.
            if let (Listen::Idle, Some(l), false) = (listen, &lan, trusted) {
                let (score, end, at) = (sora_core::claim::clarity(&u.pcm, noise), sora_core::claim::ended_ms(u.tail_secs), Instant::now());
                if l.claim(score, end) {
                    std::thread::sleep(sora_core::claim::WINDOW);
                    log(l.verdict(score, end));
                    if l.beaten(score, end, at) {
                        log("🤝 perangkat lain lebih dekat ke pengguna, dia yang menjawab");
                        continue;
                    }
                }
            }
            // Owner check before STT, like the desktop: strangers' speech never leaves the phone.
            let awake = matches!(listen, Listen::Awake(_));
            let verified = owner_until.is_some_and(|t| Instant::now() < t);
            // a cut-in that failed the voice check while the owner is verified: measured, the owner's own words over
            // Sora's reply scored 0.14 and 0.19 (threshold 0.48) and were dropped; its transcript decides instead
            let mut echo_of: Option<String> = None;
            // with music playing a sung line passes the speech checks and came back as a command: no trusted shortcut then,
            // every utterance takes the voice check
            let loud_background = vad.background() > LOUD_BACKGROUND;
            if loud_background {
                log(format!("suara latar keras (rms {:.0}): cek suara wajib", vad.background()));
            }
            let pcm = if awake && !loud_background && crate::actors::barge::trusted_follow_up(owner_until, Instant::now(), trusted) {
                log("suara: pemilik sudah diverifikasi barusan");
                u.pcm
            } else {
                let pcm = u.pcm.clone();
                match if trusted || awake { owner_follow_up(u.pcm, vp.as_ref()) } else { owner_audio(u.pcm, vp.as_ref()) } {
                    Some(p) => {
                        owner_until = Some(Instant::now() + crate::actors::barge::OWNER_TRUST);
                        p
                    }
                    None if trusted && verified => {
                        echo_of = Some(agent.last_reply());
                        pcm
                    }
                    None => continue,
                }
            };
            let mut stt = |pcm: &[i16], prompt: Option<&str>| {
                // the language Whisper heard: English speech came back translated to Indonesian (not reproduced with
                // a synthetic voice, so logged to catch it)
                let (t, _, lang) = speech::transcribe_scored(&http, &stt_ep, pcm, prompt)?;
                log(format!("STT bahasa: {lang}"));
                match &echo_of {
                    Some(reply) if !t.trim().is_empty() && sora_core::text::said(reply, &t) => Err(ECHO.to_string()),
                    _ => Ok(t),
                }
            };
            let owner_turn = echo_of.is_none();
            let u = Utterance { pcm, tail_secs: u.tail_secs };
            CANCEL.store(false, Ordering::SeqCst);
            let (result, cut) = std::thread::scope(|sc| {
                let h = sc.spawn(|| handle(&mut agent, &host, &http, &out, &mut stt, listen, u, &heard_seq));
                // the owner's own turn (or one verified a moment ago) is cut on their voice alone, for the whole reply:
                // their words over the reply score far below the threshold (measured 0.19 and 0.29 against 0.48, so a
                // long reply could not be cut once the 20 s ran out); an echo is caught by its transcript afterwards
                let cut = barge_watch(m, || h.is_finished(), |pcm| owner_turn || owner_until.is_some_and(|t| Instant::now() < t) || owner_follow_up(pcm.to_vec(), vp.as_ref()).is_some());
                (h.join().unwrap_or_else(|_| Err("jawaban berhenti mendadak".into())), cut)
            });
            pending = cut;
            owner_until = crate::actors::barge::trust_after_reply(owner_turn && result.is_ok(), matches!(result, Ok(Listen::Awake(_))), Instant::now(), owner_until);
            listen = match result {
                Ok(next) => next,
                // Sora's own reply came back through the mic: not a command, the conversation goes on
                Err(e) if e == ECHO => {
                    log("suara: gema balasan Sora sendiri, diabaikan");
                    listen
                }
                Err(e) => {
                    // the server turned the session down (expired, revoked): the app asks for a sign-in
                    if e.contains("HTTP 401") {
                        with_view(|v| v.signed_out = true);
                    }
                    log(format!("⚠ {e}"));
                    Listen::Idle
                }
            };
            if listen == Listen::Idle {
                end_voice(); // "makasih", or Sora closed the talk
            }
            with_view(|v| (v.listen, v.activity) = (if matches!(listen, Listen::Awake(_)) { "awake" } else { "idle" }.into(), String::new()));
            // Heard while thinking/speaking is stale (and partly our own voice): start fresh.
            m.drain();
            vad = Vad::default();
        }
    }
}

/// While Sora thinks and speaks (until `finished`), keeps reading the echo-cancelled mic: speech over the
/// audible reply cuts it (`CANCEL`) and that utterance comes back as the next command.
/// Only the owner cuts: seen in the card, a child talking over Sora cut her off, and only afterwards did the voice
/// check say "bukan pemilik". The speech so far is checked every half second of voice until it passes.
fn barge_watch(m: &mut audio::Mic, finished: impl Fn() -> bool, owner: impl Fn(&[i16]) -> bool) -> Option<Utterance> {
    const STEP: usize = sora_core::pcm::MIC_RATE as usize / 2;
    let mut v = Vad::default();
    let mut until = None;
    let mut checked = 0; // voiced samples at the last owner check of this utterance
    // Sora has started speaking in this turn; and whether the utterance in progress began after that.
    let (mut reply_began, mut begun_over_reply) = (false, false);
    while !finished() || until.is_some_and(|t| Instant::now() < t) {
        let Ok(chunk) = m.read(CHUNK) else { break };
        // Only speech that starts once the canceller has converged counts: an utterance opened on the cold
        // canceller's leak stayed open until it warmed and then cut at once.
        if !sora_core::aec::warmed() {
            v = Vad::default();
            continue;
        }
        let was_speaking = v.speaking();
        let done = v.push(&chunk);
        reply_began |= speak_level() > 0.0;
        if v.speaking() && !was_speaking {
            begun_over_reply = reply_began;
            checked = 0;
        }
        if until.is_none()
            && crate::actors::barge::cut_in(speak_level() > 0.0, begun_over_reply, v.voiced())
            && v.voiced() >= checked + STEP
            && {
                checked = v.voiced();
                owner(v.current())
            }
        {
            CANCEL.store(true, Ordering::SeqCst);
            until = Some(Instant::now() + LISTEN_FOR);
            v.hold(); // the owner keeps talking: a short pause must not end the command
            log(format!("⏹ dipotong oleh suara pengguna (level balasan {:.2})", speak_level()));
        }
        if until.is_some() {
            // the owner is talking now: the composer's wave follows their voice (it stayed flat until they stopped)
            with_view(|w| (w.listen, w.mic_level, w.mic_speaking) = ("awake".into(), level(&chunk), v.speaking()));
            if let Some(u) = done.into_iter().next() {
                return Some(u);
            }
        }
    }
    None
}

// shortcut: same flow as firmware/src/engine.rs `handle` (no camera); move both into sora-core
// once a third copy would be needed.
#[allow(clippy::too_many_arguments)]
fn handle(agent: &mut Agent, host: &PhoneHost, http: &UreqHttp, out: &audio::Out, stt: sora_core::agent::Stt, listen: Listen, u: Utterance, seq: &AtomicU32) -> Result<Listen, String> {
    let heard = match listen {
        Listen::Idle => hear_wake(stt, host, &agent.cfg.wake, &u.pcm)?,
        Listen::Awake(_) => hear_command(stt, host, &agent.cfg, &u.pcm)?,
    };
    // Woken from waiting for the wake word: the last conversation is over, like closing ChatGPT's voice mode.
    if matches!(listen, Listen::Idle) && heard != Heard::NotWake {
        agent.reset();
        log("🆕 percakapan baru");
    }
    let text = match heard {
        Heard::NotWake => return Ok(listen),
        Heard::WakeOnly => {
            chime(out);
            return Ok(Listen::Awake(Instant::now() + LISTEN_FOR));
        }
        Heard::Stop => {
            log("👋 percakapan selesai");
            return Ok(Listen::Idle);
        }
        Heard::Command(t) => t,
    };
    answer(agent, host, http, out, text, seq, true)
}

/// Answers one command; `speak` false = text only (typed with voice mode off).
fn answer(agent: &mut Agent, host: &PhoneHost, http: &UreqHttp, out: &audio::Out, text: String, seq: &AtomicU32, speak: bool) -> Result<Listen, String> {
    set_heard(&text, seq);
    log(format!("perintah: {text}"));
    chat::follow(agent.session_id());
    chat::user(&text);
    let thanks = crate::actors::barge::is_thanks(&text);
    with_view(|v| (v.listen, v.activity) = ("busy".into(), "activity.thinking".into()));
    let (tts, voice) = (agent.cfg.tts.clone().filter(|_| speak && SPEAK.load(Ordering::SeqCst)), agent.cfg.voice.clone());
    chat::hold(tts.is_some()); // spoken: the reply's text appears with her voice, not ahead of it
    let reply = agent.ask(http, host, text, &mut |line| {
        if let Some(e) = &tts {
            speech::say(http, host, out, e, &voice, line);
        }
    });
    match &reply {
        Ok(Some(_)) if tts.is_some() => {} // shown with the voice, below
        Ok(Some(_)) => chat::done(&agent.saved_reply().unwrap_or_default()),
        Ok(None) => chat::stopped(),
        Err(e) => {
            chat::failed(e);
            // spoken too in voice mode: the server lets exactly this line through to the voice (refusals.md)
            if let (Some(line), Some(t)) = (sora_core::net::blocked(e), &tts) {
                speech::say(http, host, out, t, &voice, &line);
            }
        }
    }
    let reply = reply?;
    if let (Some(r), Some(e)) = (reply, &tts) {
        say_shown(http, host, out, e, &voice, &r);
        chat::done(&agent.saved_reply().unwrap_or_default());
    }
    agent.save_session(http, host);
    if thanks || agent.ended {
        log("👋 percakapan selesai");
        return Ok(Listen::Idle);
    }
    Ok(Listen::Awake(Instant::now() + FOLLOW_UP_FOR))
}

/// Speaks the reply while its text appears in the chat as far as she has said it: the bytes the speaker has played
/// against the audio's length (`speech::say_marked`). What is left shows once she stops (`chat::done`).
fn say_shown(http: &UreqHttp, host: &PhoneHost, out: &audio::Out, e: &sora_core::Endpoint, voice: &str, spoken: &str) {
    let shown = chat::shown_now();
    let letters = shown.chars().filter(|c| c.is_alphanumeric()).count();
    let mark = std::sync::Mutex::new(None::<(usize, bool)>);
    let stop = std::sync::atomic::AtomicBool::new(false);
    std::thread::scope(|sc| {
        sc.spawn(|| {
            let mut last = String::new();
            while !stop.load(Ordering::Relaxed) {
                // the speaker's count is this reply's only once it has handed audio over
                let part = mark.lock().unwrap_or_else(|e| e.into_inner()).map_or(0.0, |(w, all)| crate::actors::barge::said_share(audio::played(), w, all, letters));
                let s = crate::actors::barge::shown_part(&shown, part);
                if s.len() > last.len() {
                    chat::reveal(&s);
                    last = s;
                }
                std::thread::sleep(Duration::from_millis(80));
            }
        });
        speech::say_marked(http, host, out, e, voice, spoken, &mut |w, all| *mark.lock().unwrap_or_else(|e| e.into_inner()) = Some((w, all)));
        stop.store(true, Ordering::Relaxed);
    });
}

/// Voice mode ends with the talk (silence, "makasih", Sora closing it): back to text mode, the mic closed.
fn end_voice() {
    if VOICE.swap(false, Ordering::SeqCst) {
        chat::mode(false);
    }
}
