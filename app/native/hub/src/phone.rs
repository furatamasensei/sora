//! Sora on the phone, the same assistant the desktop runs: its own mic and speaker (AAudio), wake word,
//! owner voice check (the WeSpeaker model through tract), mandatory voice setup, STT, the agent, spoken
//! replies, and a `PhoneView` for the UI ~10×/s. It listens only while it is the nearest brain (`Ear`:
//! not linked to the glasses, which — or the laptop through them — are the brain whenever in reach), and
//! it runs the voice model for the glasses, which can't (`VerifyGlasses`).
use crate::signals::{PhoneCommand, PhonePlay, PhoneToolCall, PhoneVerdict, PhoneView, VoiceprintSaved};
use rinf::{DartSignal, DartSignalBinary, RustSignal};
use serde_json::Value;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::mpsc::{channel, Receiver, Sender};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::{Duration, Instant};
use yui_core::agent::{hear_command, hear_wake, Heard};
use yui_core::ureq_http::UreqHttp;
use yui_core::vad::{Utterance, Vad};
use yui_core::voice::{self, enroll_lines, Embed, Tract, Voiceprint, ENROLL_TAKES};
use yui_core::{speech, Agent, Event, Host, Photo, Stt};

const MODEL: &[u8] = include_bytes!("../../../../host/models/wespeaker_en_voxceleb_resnet34.onnx");
const LISTEN_FOR: Duration = Duration::from_secs(8);
const FOLLOW_UP_FOR: Duration = Duration::from_secs(20);
const CHUNK: usize = protocol::MIC_RATE as usize / 10; // 100 ms

static EAR: AtomicBool = AtomicBool::new(false);
/// The app is on screen. This phone's hotword DSP can't share the mic (concurrentCapture: false), so any
/// open mic stream switches "Ok Google" off: the mic is held only while the app is in front.
static FRONT: AtomicBool = AtomicBool::new(true);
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
}

pub fn start() {
    let (cmd_tx, cmd_rx) = channel::<Cmd>();
    let (tool_tx, tool_rx) = channel();
    let _ = TOOL_TX.set(Mutex::new(tool_tx));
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
                PhoneCommand::Ear { on } => EAR.store(on, Ordering::SeqCst),
                PhoneCommand::Front { on } => FRONT.store(on, Ordering::SeqCst),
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
                PhoneCommand::VerifyGlasses { id, frames, feats, voiceprint } => {
                    std::thread::spawn(move || {
                        let r = verify_glasses(frames as usize, &feats, &voiceprint);
                        let (ok, text) = match r {
                            Ok(s) => (true, format!("{s:.3}")),
                            Err(e) => (false, e),
                        };
                        log(format!("cek suara untuk kacamata: {text}"));
                        PhoneVerdict { id, ok, text }.send_signal_to_dart();
                    });
                }
            }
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

fn snapshot(v: &PhoneView) -> PhoneView {
    PhoneView {
        ai_missing: v.ai_missing.clone(),
        listen: v.listen.clone(),
        wake: v.wake.clone(),
        providers: v.providers.clone(),
        has_tts: v.has_tts,
        speak: v.speak,
        voice: v.voice,
        enroll_step: v.enroll_step,
        enroll_total: v.enroll_total,
        enroll_line: v.enroll_line.clone(),
        ear: v.ear,
        mic_speaking: v.mic_speaking,
        mic_level: v.mic_level,
        heard: v.heard.clone(),
        heard_id: v.heard_id,
        speak_level: v.speak_level,
        activity: v.activity.clone(),
        reply: v.reply.clone(),
        log: v.log.clone(),
        lan_peers: v.lan_peers.clone(),
        signed_out: v.signed_out,
    }
}

fn with_view(f: impl FnOnce(&mut PhoneView)) {
    if let Ok(mut g) = VIEW.lock() {
        f(g.get_or_insert_with(|| PhoneView {
            ai_missing: vec![],
            listen: "idle".into(),
            wake: String::new(),
            providers: String::new(),
            has_tts: false,
            speak: true,
            voice: -1.0,
            enroll_step: 0,
            enroll_total: ENROLL_TAKES as u32,
            enroll_line: String::new(),
            ear: false,
            mic_speaking: false,
            mic_level: 0.0,
            heard: String::new(),
            heard_id: 0,
            speak_level: 0.0,
            activity: String::new(),
            reply: String::new(),
            log: vec![],
            lan_peers: vec![],
            signed_out: false,
        }));
    }
}

/// A line for the UI's log (kept to the last 200), like the desktop's.
fn log(s: impl Into<String>) {
    let s = s.into();
    let t = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.as_secs());
    let line = format!("{:02}:{:02}:{:02}  {s}", (t / 3600 + 7) % 24, t / 60 % 60, t % 60); // shortcut: WIB clock for the log only
    with_view(|v| {
        v.log.push(line);
        if v.log.len() > 200 {
            v.log.remove(0);
        }
    });
}

/// Loudness on the desktop meter's log scale (0..1).
fn level(s: &[i16]) -> f32 {
    let rms = (s.iter().map(|&v| (v as f32).powi(2)).sum::<f32>() / s.len().max(1) as f32).sqrt();
    ((rms.max(1.0).log10() - 1.5) / 3.0).clamp(0.0, 1.0)
}

fn set_speak_level(l: f32) {
    if let Ok(mut g) = SPEAK_LEVEL.lock() {
        *g = (l, Some(Instant::now()));
    }
}

fn speak_level() -> f32 {
    SPEAK_LEVEL.lock().ok().filter(|g| g.1.is_some_and(|t| t.elapsed() < Duration::from_millis(250))).map_or(0.0, |g| g.0)
}

fn verify_glasses(frames: usize, feats: &str, vp: &str) -> Result<f32, String> {
    use base64::Engine;
    let vp = Voiceprint::from_json(vp).ok_or("voiceprint rusak")?;
    let b = base64::engine::general_purpose::STANDARD.decode(feats).map_err(|e| e.to_string())?;
    let f = voice::dequantize(&b);
    if f.len() != frames * voice::MELS || frames < voice::MIN_FRAMES {
        return Err("fitur suara rusak".into());
    }
    let m = MODEL_READY.get().ok_or("model suara belum siap")?;
    let e = m.lock().map_err(|e| e.to_string())?.embed_features(&f, frames)?;
    Ok(voice::cosine(&voice::normalize(e), &vp.emb))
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

#[derive(Clone, Copy, PartialEq)]
enum Listen {
    Idle,
    Awake(Instant),
}

/// Provider settings without secrets; the keys are the session token the app passes in `Start`.
const BUILT_ENV: &str = include_str!("../phone.env");

fn run(env: String, tools: &str, tool_rx: Receiver<(u32, bool, String)>, cmd_rx: Receiver<Cmd>) -> Result<(), String> {
    let dir = data_dir();
    let _ = std::fs::remove_file(dir.join("sora.env")); // an older build kept pasted API keys here
    let env = format!("{BUILT_ENV}\n{env}"); // later lines win: the session's keys
    let cfg = match yui_core::parse_config(&env) {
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
    let host = PhoneHost { dir, tools: serde_json::from_str(tools).unwrap_or_default(), tool_rx: Mutex::new(tool_rx), next_tool: AtomicU32::new(0), tz };
    let http = UreqHttp::new();
    let mut agent = Agent::new(cfg);
    let mut mic: Option<audio::Mic> = None;
    let out = audio::Out;
    let lan = yui_core::claim::Lan::start("hp").map_err(log).ok();
    let (mut vad, mut listen, mut ear) = (Vad::default(), Listen::Idle, None);
    // Like the desktop: no voiceprint yet = the voice setup comes first.
    let mut enroll: Option<Vec<Vec<f32>>> = vp.is_none().then(Vec::new);
    let heard_seq = Arc::new(AtomicU32::new(0));
    loop {
        while let Ok(c) = cmd_rx.try_recv() {
            match c {
                Cmd::StartEnroll => enroll = Some(vec![]),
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
        let step = enroll.as_ref().map(|e| e.len());
        let lines = enroll_lines(&agent.cfg.wake);
        with_view(|v| {
            v.enroll_step = step.map_or(0, |n| n as u32 + 1);
            v.enroll_line = step.map_or(String::new(), |n| lines[n.min(ENROLL_TAKES - 1)].clone());
        });
        // Recording the voice needs the mic even while the glasses are the brain.
        let on = FRONT.load(Ordering::SeqCst) && (EAR.load(Ordering::SeqCst) || enroll.is_some());
        if ear != Some(on) {
            ear = Some(on);
            with_view(|v| v.ear = on);
            log(if on { format!("🎙 HP mendengarkan: ucapkan \"{}\"", agent.cfg.wake) } else { "kacamata tersambung: dia (atau laptop lewat dia) yang jadi otak, HP diam".into() });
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
        let m = match &mic {
            Some(m) => m,
            None => mic.insert(audio::Mic::open()?),
        };
        let chunk = m.read(CHUNK)?;
        if let Some(l) = &lan {
            l.tick();
        }
        if let Listen::Awake(t) = listen {
            if vad.speaking() {
                listen = Listen::Awake(t.max(Instant::now() + LISTEN_FOR));
            } else if Instant::now() > t {
                listen = Listen::Idle;
            }
        }
        let noise = vad.noise();
        let done = vad.push(&chunk);
        let (lv, sp) = (level(&chunk), vad.speaking());
        let awake = matches!(listen, Listen::Awake(_));
        with_view(|v| {
            (v.mic_level, v.mic_speaking) = (lv, sp);
            v.listen = if awake { "awake".into() } else { "idle".into() };
        });
        for u in done {
            if let Some(takes) = enroll.as_mut() {
                match enroll_take(&http, &stt_ep, &lines[takes.len().min(ENROLL_TAKES - 1)], &u.pcm, &heard_seq) {
                    Ok(e) => takes.push(e),
                    Err(e) => log(e),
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
            // The laptop or the glasses may have heard it too: the nearest one answers.
            if let (Listen::Idle, Some(l)) = (listen, &lan) {
                let (score, end, at) = (yui_core::claim::clarity(&u.pcm, noise), yui_core::claim::ended_ms(u.tail_secs), Instant::now());
                if l.claim(score, end) {
                    std::thread::sleep(yui_core::claim::WINDOW);
                    log(l.verdict(score, end));
                    if l.beaten(score, end, at) {
                        log("🤝 perangkat lain lebih dekat ke pengguna, dia yang menjawab");
                        continue;
                    }
                }
            }
            // Owner check before STT, like the desktop: strangers' speech never leaves the phone.
            let pcm = match owner_audio(u.pcm, vp.as_ref()) {
                Some(p) => p,
                None => continue,
            };
            let mut stt = |pcm: &[i16], prompt: Option<&str>| speech::transcribe(&http, &stt_ep, pcm, prompt);
            let u = Utterance { pcm, tail_secs: u.tail_secs };
            listen = match handle(&mut agent, &host, &http, &out, &mut stt, listen, u, &heard_seq) {
                Ok(next) => next,
                Err(e) => {
                    // the server turned the session down (expired, revoked): the app asks for a sign-in
                    if e.contains("HTTP 401") {
                        with_view(|v| v.signed_out = true);
                    }
                    log(format!("⚠ {e}"));
                    Listen::Idle
                }
            };
            with_view(|v| (v.listen, v.activity) = (if matches!(listen, Listen::Awake(_)) { "awake" } else { "idle" }.into(), String::new()));
            // Heard while thinking/speaking is stale (and partly our own voice): start fresh.
            m.drain();
            vad = Vad::default();
        }
    }
}

/// The owner's parts of `pcm` (all of it without a voiceprint or before the model has loaded).
fn owner_audio(pcm: Vec<i16>, vp: Option<&Voiceprint>) -> Option<Vec<i16>> {
    let (Some(v), Some(m)) = (vp, MODEL_READY.get()) else { return Some(pcm) };
    let (keep, scores) = m.lock().ok()?.owner_parts(&pcm, v);
    let sc: Vec<String> = scores.iter().map(|x| format!("{x:.2}")).collect();
    let kept = scores.iter().filter(|&&x| x >= v.threshold).count();
    log(format!("suara: skor [{}] (ambang {:.2}) → {kept}/{} bagian pemilik", sc.join(" "), v.threshold, scores.len()));
    (!keep.is_empty()).then_some(keep)
}

fn set_heard(t: &str, seq: &AtomicU32) {
    let id = seq.fetch_add(1, Ordering::SeqCst) + 1;
    with_view(|v| (v.heard, v.heard_id) = (t.to_string(), id));
}

/// One voice-setup take: it counts only if it says the line on screen (like the desktop's).
fn enroll_take(http: &UreqHttp, stt: &yui_core::Endpoint, line: &str, pcm: &[i16], seq: &AtomicU32) -> Result<Vec<f32>, String> {
    let heard = speech::transcribe(http, stt, pcm, Some(line))?;
    set_heard(&heard, seq);
    if !yui_core::text::said(&heard, line) {
        return Err(format!("rekam suara: dengar \"{heard}\", bukan \"{line}\" → ulangi"));
    }
    MODEL_READY.get().ok_or("model suara belum siap, ulangi sebentar lagi")?.lock().map_err(|e| e.to_string())?.embed(pcm)
}

// shortcut: same flow as firmware/src/engine.rs `handle` (no camera, no barge-in); move both into yui-core
// once a third copy would be needed.
#[allow(clippy::too_many_arguments)]
fn handle(agent: &mut Agent, host: &PhoneHost, http: &UreqHttp, out: &audio::Out, stt: yui_core::agent::Stt, listen: Listen, u: Utterance, seq: &AtomicU32) -> Result<Listen, String> {
    let heard = match listen {
        Listen::Idle => hear_wake(stt, host, &agent.cfg.wake, &u.pcm)?,
        Listen::Awake(_) => hear_command(stt, host, &agent.cfg, &u.pcm)?,
    };
    let text = match heard {
        Heard::NotWake => return Ok(listen),
        Heard::WakeOnly => {
            chime(out);
            return Ok(Listen::Awake(Instant::now() + LISTEN_FOR));
        }
        Heard::Stop => return Ok(Listen::Awake(Instant::now() + FOLLOW_UP_FOR)),
        Heard::Command(t) => t,
    };
    set_heard(&text, seq);
    log(format!("perintah: {text}"));
    with_view(|v| (v.listen, v.activity) = ("busy".into(), "Berpikir…".into()));
    let (tts, voice) = (agent.cfg.tts.clone().filter(|_| SPEAK.load(Ordering::SeqCst)), agent.cfg.voice.clone());
    let reply = agent.ask(http, host, text, &mut |line| {
        if let Some(e) = &tts {
            speech::say(http, host, out, e, &voice, line);
        }
    })?;
    if let Some(r) = reply {
        if let Some(e) = &tts {
            speech::say(http, host, out, e, &voice, &r);
        }
    }
    Ok(Listen::Awake(Instant::now() + FOLLOW_UP_FOR))
}

/// Plays a prerecorded clip in 100 ms pieces (so the orb follows it) until a newer `PhonePlay` arrives.
fn play(pcm: &[u8], id: u32) {
    let current = || PLAY_GEN.load(Ordering::SeqCst) == id;
    let Ok(mut s) = yui_core::Speaker::open(&audio::Out) else { return };
    for c in pcm.chunks(4_800) {
        if !current() || !s.write(c) {
            break;
        }
    }
    s.finish(&|| !current());
}

/// Two rising beeps when the wake word is recognised.
fn chime(out: &audio::Out) {
    let Ok(mut s) = yui_core::Speaker::open(out) else { return };
    let tone = |hz: f32, ms: usize| {
        let n = 24 * ms;
        (0..n).flat_map(move |i| {
            let fade = (i.min(n - i) as f32 / 240.0).min(1.0);
            (((i as f32 * hz * std::f32::consts::TAU / 24_000.0).sin() * 9000.0 * fade) as i16).to_le_bytes()
        })
    };
    let pcm: Vec<u8> = tone(880.0, 90).chain(tone(1320.0, 120)).collect();
    s.write(&pcm);
    s.finish(&|| false);
}

struct PhoneHost {
    dir: PathBuf,
    tools: Vec<Value>,
    tool_rx: Mutex<Receiver<(u32, bool, String)>>,
    next_tool: AtomicU32,
    tz: (i32, String),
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
        false // shortcut: no barge-in on the phone yet (speaker right next to the mic needs echo cancelling)
    }

    fn photo(&self, _save: Option<String>) -> Result<Photo, String> {
        Err("kamera ada di kacamata, dan kacamata sedang tidak tersambung".into())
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

/// Mic in and speaker out through AAudio (NDK), no JNI needed.
mod audio {
    use ndk::audio::{AudioDirection, AudioError, AudioFormat, AudioStream, AudioStreamBuilder};
    use yui_core::{Sink, Speaker};

    /// Frames moved. ndk 0.9's read/write turn every non-zero return into an error, so a successful
    /// count (seen on the phone: "__Unknown(1600)") comes back as `Err(__Unknown(n))` with n > 0.
    fn frames(r: Result<u32, AudioError>) -> Result<usize, AudioError> {
        match r {
            Err(AudioError::__Unknown(n)) if n > 0 => Ok(n as usize),
            r => r.map(|n| n as usize),
        }
    }

    fn stream(dir: AudioDirection, rate: i32) -> Result<AudioStream, String> {
        // AAudio's default input preset is already VOICE_RECOGNITION.
        let b = AudioStreamBuilder::new().map_err(|e| format!("AAudio: {e}"))?.direction(dir).sample_rate(rate).channel_count(1).format(AudioFormat::PCM_I16);
        let s = b.open_stream().map_err(|e| format!("AAudio buka: {e}"))?;
        s.request_start().map_err(|e| format!("AAudio mulai: {e}"))?;
        Ok(s)
    }

    pub struct Mic(AudioStream);

    impl Mic {
        pub fn open() -> Result<Self, String> {
            stream(AudioDirection::Input, protocol::MIC_RATE as i32).map(Self).map_err(|e| format!("mic HP: {e} (izin mikrofon?)"))
        }

        /// Blocks until `n` samples (or what came within 1 s) arrived.
        pub fn read(&self, n: usize) -> Result<Vec<i16>, String> {
            let mut b = vec![0i16; n];
            // SAFETY: `b` holds `n` mono i16 frames.
            let got = frames(unsafe { self.0.read(b.as_mut_ptr().cast(), n as i32, 1_000_000_000) }).map_err(|e| format!("mic HP: {e}"))?;
            b.truncate(got);
            Ok(b)
        }

        /// Throws away what was buffered (our own reply, speech heard while busy).
        pub fn drain(&self) {
            let mut b = vec![0i16; 1600];
            // SAFETY: as in `read`; zero timeout returns what is already there.
            while frames(unsafe { self.0.read(b.as_mut_ptr().cast(), b.len() as i32, 0) }).is_ok_and(|n| n > 0) {}
        }
    }

    pub struct Out;

    impl Speaker for Out {
        fn open(&self) -> Result<Box<dyn Sink>, String> {
            Ok(Box::new(OutSink(stream(AudioDirection::Output, 24_000)?)))
        }
    }

    struct OutSink(AudioStream);

    impl OutSink {
        fn put(&self, pcm: &[u8]) -> bool {
            let s: Vec<i16> = pcm.chunks_exact(2).map(|c| i16::from_le_bytes([c[0], c[1]])).collect();
            let mut off = 0;
            while off < s.len() {
                // SAFETY: the slice from `off` holds `s.len() - off` frames.
                match frames(unsafe { self.0.write(s[off..].as_ptr().cast(), (s.len() - off) as i32, 1_000_000_000) }) {
                    Ok(n) if n > 0 => off += n,
                    _ => return false,
                }
            }
            true
        }
    }

    impl Sink for OutSink {
        fn write(&mut self, pcm: &[u8]) -> bool {
            let s: Vec<i16> = pcm.chunks_exact(2).map(|c| i16::from_le_bytes([c[0], c[1]])).collect();
            super::set_speak_level(super::level(&s));
            self.put(pcm)
        }

        fn finish(self: Box<Self>, _cancel: &dyn Fn() -> bool) {
            // Push the buffer's worth of silence so the tail plays out, then wait for it.
            let frames = self.0.buffer_size_in_frames().max(2400) as usize;
            self.put(&vec![0u8; frames * 2]);
            std::thread::sleep(std::time::Duration::from_millis(frames as u64 * 1000 / 24_000));
            let _ = self.0.request_stop();
            super::set_speak_level(0.0);
        }
    }
}
