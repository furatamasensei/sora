//! The computer side of Sora as one state machine, independent of any UI. Call [`Hub::poll`] often
//! (every ~20-50 ms, and whenever `notify` fires), send it commands, and draw [`Hub::view`].
use crate::assistant::{self, Job, Next, Out};
use crate::link::{self, Event, Link};
use crate::presence::{self, Presence};
use crate::{ears, speaker, Notify};
use protocol::*;
use std::collections::{BTreeMap, VecDeque};
use std::sync::Arc;
use std::time::{Duration, Instant};
use sora_core::vad::{Utterance, Vad};

/// How long to keep listening for a command without the wake word: after the chime, and after a
/// reply (longer: the user may still be reading it).
const LISTEN_FOR: Duration = Duration::from_secs(8);
const FOLLOW_UP_FOR: Duration = Duration::from_secs(20);
/// A question this soon after the wake ack is trusted even when it sounds noisy: outdoors the laptop
/// mic is too far from the enrolled voiceprint, and asking for the wake word again loses the question.
const TRUST_AFTER_WAKE: Duration = Duration::from_secs(8);
/// Share of an utterance RNNoise must hear as a voice before it's transcribed (see `on_utterance`).
const MIN_VOICE_SHARE: f32 = 0.35;
/// Wire chunks for a whole clip sent to the glasses (24 kHz mono PCM16): small enough for the board.
const SAY_CHUNK: usize = 6 * 1024;
/// The camera goes back to standby after this long without speech.
const CAM_IDLE: Duration = Duration::from_secs(5);

#[derive(PartialEq, Clone, Copy, Debug)]
enum Listen {
    /// Waiting for the wake word.
    Idle,
    /// An utterance is being checked for the wake word.
    Checking,
    /// Woken: the next utterance is a command (until the deadline).
    Awake(Instant),
    Busy,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ListenView {
    Idle,
    Checking,
    Awake,
    Busy,
}

/// One chat-page event (the hub crate sends it as `ChatEvent`; contract: specs/003-chat-composer/contracts/chat-signals.md).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ChatEv {
    pub kind: &'static str,
    pub session: String,
    pub id: u32,
    pub text: String,
    pub turns: String,
}

/// Where the chat page is in the current conversation.
#[derive(Default)]
struct ChatState {
    session: String,
    next: u32,
    reply: u32,
    shown: String,
    /// The finished reply's stored form (secrets as `[rahasia]`).
    saved: String,
    /// A reply is being written for a turn the chat showed.
    replying: bool,
    stopped: bool,
    failed: bool,
    /// The plain line for a turn the server refused (subscription or quota), shown instead of the generic note.
    blocked: Option<String>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ChatKind {
    User,
    Tool,
    Photo,
    Bot,
    Error,
}

#[derive(Clone, Debug)]
pub struct ChatItem {
    pub kind: ChatKind,
    pub text: String,
    pub photo: Option<Arc<Vec<u8>>>,
}

/// Everything a UI shows, as plain data.
#[derive(Clone, Debug, Default)]
pub struct View {
    /// Unpaired glasses' camera view: (sequence, w, h, gray pixels); a new sequence = a new frame.
    pub scan: Option<(u32, u16, u16, Arc<Vec<u8>>)>,
    /// Unpaired glasses' pairing progress: (sequence, state, text).
    pub pair: Option<(u32, String, String)>,
    pub ports: Vec<String>,
    pub port: String,
    pub link: Option<LinkView>,
    pub presence: PresenceView,
    pub info: Option<DeviceInfo>,
    pub ai: AiView,
    pub chat: Vec<ChatItem>,
    pub cam_awake: bool,
    pub mic: MicView,
    pub aps: Vec<WifiAp>,
    pub wifi_scanning: bool,
    pub wifi: Option<WifiStatus>,
    pub ble: Vec<BleDevice>,
    pub ble_scanning: bool,
    pub ble_adv: bool,
    /// The computer's own mics, speakers and cameras right now.
    pub devices: crate::devices::Devices,
    pub log: Vec<String>,
    pub notice: Option<String>,
    /// What speech-to-text heard last.
    pub heard: String,
    pub heard_id: u32,
    /// Loudness (0..1) of the spoken reply playing now.
    pub speak_level: f32,
    /// The mic Sora listens on hears nothing at all: (its name, an input that does hear the room) to offer.
    pub mic_suggest: Option<(String, String)>,
}

#[derive(Clone, Debug, Default)]
pub struct LinkView {
    pub alive: bool,
    pub wifi: bool,
    pub ping_ms: Option<f32>,
    pub corrupt: u32,
}

#[derive(Clone, Debug, Default)]
pub struct PresenceView {
    /// "near" / "away" / "unknown" (no Bluetooth on this computer).
    pub state: String,
    pub rssi: Option<f32>,
    pub threshold: f32,
    pub error: Option<String>,
    pub ip: Option<String>,
}

#[derive(Clone, Debug)]
pub struct AiView {
    /// .env variables still missing; non-empty = assistant off.
    pub missing: Vec<String>,
    pub env_path: String,
    pub listen: ListenView,
    pub status: Option<String>,
    pub wake: String,
    pub providers: String,
    pub usd: f64,
    pub searches: u32,
    /// None = no TTS configured.
    pub speak: Option<bool>,
    /// Owner voiceprint threshold (None = answers anyone).
    pub voice: Option<f32>,
    /// Counts the voiceprint saves on this computer (`Out::VoiceSaved`): a change = send it to the account.
    pub voice_saved: u32,
    /// While enrolling: (step 1-based, total, sentence to say).
    pub enroll: Option<(usize, usize, String)>,
    pub standalone: String,
}

const UNPAIRED_NOTICE: &str = "notice.unpaired";

impl Default for AiView {
    fn default() -> Self {
        Self {
            missing: vec![],
            env_path: assistant::ENV_PATH.into(),
            listen: ListenView::Idle,
            status: None,
            wake: String::new(),
            providers: String::new(),
            usd: 0.0,
            searches: 0,
            speak: None,
            voice: None,
            voice_saved: 0,
            enroll: None,
            standalone: String::new(),
        }
    }
}

#[derive(Clone, Debug, Default)]
pub struct MicView {
    pub speaking: bool,
    /// RMS of the last 100 ms, and the same on a 0..1 log scale for a level bar.
    pub rms: f32,
    pub level: f32,
    /// RNNoise's probability (0..1) that it's a human voice right now.
    pub voice: f32,
    /// Peaks (0..1) of the last 3 s in 300 columns, for a waveform.
    pub wave: Vec<f32>,
}

pub struct Hub {
    /// Voice mode (the chat's mic button): listening without a wake word. Off, the computer ignores speech.
    voice_mode: bool,
    chat_state: ChatState,
    chat_out: Vec<ChatEv>,
    notify: Notify,
    session_env: String,
    ports: Vec<String>,
    port: String,
    link: Option<Link>,
    info: Option<DeviceInfo>,
    ping_sent: BTreeMap<u32, Instant>,
    ping_ms: Option<f32>,
    ping_seq: u32,
    last_poll: Instant,
    last_rx: Option<Instant>,
    /// When the current link opened: until the board answers once, only GetInfo goes out.
    connected_at: Option<Instant>,
    /// The voiceprint already went out on this link (resent on the first Info, not at connect).
    vp_sent: bool,
    corrupt: u32,
    /// Bluetooth presence of the glasses: the computer is the brain only while they're near.
    presence: Presence,
    near: presence::State,
    last_wifi_try: Option<Instant>,
    aps: Vec<WifiAp>,
    wifi_scanning: bool,
    wifi: Option<WifiStatus>,
    ble: Vec<BleDevice>,
    ble_scanning: bool,
    ble_adv: bool,
    /// Voice assistant; Err = .env variables still missing, so it never starts.
    ai: Result<assistant::Assistant, Vec<String>>,
    chat: Vec<ChatItem>,
    ai_status: Option<String>,
    listen: Listen,
    /// One VAD per ear ([`ears::GLASSES`], [`ears::LAPTOP`]); `pick` answers a sentence heard by both once.
    ears: [Vad; 2],
    /// openWakeWord detector per ear, when its models are installed (else the Whisper wake check only).
    kws: [Option<crate::wake::WakeDetector>; 2],
    /// Loaded lazily on that ear's first audio: a failing ear must not swallow the other's detector.
    kws_failed: [bool; 2],
    /// The ack already played for the phrase the detector just heard: the next utterance is a command.
    kws_woke: bool,
    /// When the wake ack played: its question is trusted for [`TRUST_AFTER_WAKE`] (see `on_utterance`).
    wake_at: Option<Instant>,
    /// Silero segmentation per ear: cuts utterances by speech probability, not by level (a steady hum
    /// kept the energy VAD above its floor forever). `None` = model missing: `ears` cuts them instead.
    seg: [Option<crate::silero::Segmenter>; 2],
    /// How long the owner pauses mid-sentence; one rhythm shared by both ears.
    seg_rhythm: std::sync::Arc<std::sync::Mutex<crate::silero::Rhythm>>,
    /// One load attempt per ear: a missing model must not be retried for every chunk.
    seg_tried: [bool; 2],
    pick: ears::Pick,
    laptop_mic: Option<std::sync::mpsc::Receiver<Vec<i16>>>,
    /// Claims with the other brains on the LAN (glasses on their own, phone) so one "hey sora" is answered once.
    lan: Option<sora_core::claim::Lan>,
    /// Utterance waiting for rival claims: (audio, frame mark, our score, speech end in Unix ms, claimed at).
    claim_wait: Option<(Vec<i16>, Option<u32>, f32, i64, Instant)>,
    /// Noise cancelling for the meter/circle (level + RNNoise voice probability).
    nr: crate::denoise::Denoiser,
    /// Last 3 s of the always-on mic stream (meter + waveform).
    live: VecDeque<i16>,
    last_audio: Option<Instant>,
    /// The glasses' stream has been seen since the last link (diagnostic: `Mic(true)` produced audio).
    glasses_audio: bool,
    /// The camera watches (wakes from standby) until then; it starts when speech starts.
    cam_until: Option<Instant>,
    /// Utterance that finished while the previous one was still being wake-checked.
    pending: Option<(Vec<i16>, Option<u32>)>,
    /// Ids for frames pinned on the board (`CamMark`).
    mark_id: u32,
    /// The wake chime, 24 kHz mono PCM16.
    chime: Vec<u8>,
    voice: Option<f32>,
    voice_saved: u32,
    /// Last moment the spoken reply was audible on the speaker.
    last_spoken: Option<Instant>,
    /// Laptop speaker used when the reply was routed to the glasses but the link died mid-answer.
    local_say: Option<std::sync::Arc<crate::audio::Output>>,
    /// dev log: temporary until the speaker amp is fitted — bytes of the clip being routed and where it went.
    say_bytes: usize,
    say_glasses: bool,
    say_ack: bool,
    /// The glasses' speaker is playing a reply: `Out::Say` arrived and `Out::SayEnd` has not.
    glasses_saying: bool,
    /// Some(takes recorded) while enrolling the owner's voice.
    enroll: Option<usize>,
    /// State to return to if a command turns out not to be the owner's voice.
    resume: Option<Listen>,
    /// Speech heard while busy, waiting for the barge-in verdict: (id, audio, frame mark, stop?).
    barge: Option<(u64, Vec<i16>, Option<u32>, Option<bool>)>,
    barge_id: u64,
    /// The utterance in progress was already sent for an early barge-in check.
    barge_early: bool,
    /// An early barge-in cut the reply: the turn in progress is the owner's next command.
    barge_cut: bool,
    usd: f64,
    searches: u32,
    log: VecDeque<String>,
    notice: Option<String>,
    started: Instant,
    scan: Option<(u32, u16, u16, Arc<Vec<u8>>)>,
    devices: Arc<std::sync::Mutex<crate::devices::Devices>>,
    mic_tried: Option<Instant>,
    /// The input actually open, the system default it was opened for, and its raw peak (f32 bits).
    mic_name: String,
    mic_default: String,
    mic_peak: Option<Arc<std::sync::atomic::AtomicU32>>,
    /// Loudest raw sample since the 5 s window started.
    mic_window: Option<(Instant, f32)>,
    /// Inputs already searched for a replacement this session (searching opens other mics: once each).
    mic_searched: Vec<String>,
    mic_search: Option<std::sync::mpsc::Receiver<Vec<(String, f32)>>>,
    mic_suggest: Option<(String, String)>,
    /// The last reason the laptop mic failed to open: retried every 5 s, logged only when it changes.
    mic_err: Option<String>,
    pair: Option<(u32, String, String)>,
}

/// The glasses are not in this release (the app's `glassesEnabled`): no Bluetooth scan for their beacon and no
/// probing for their USB/WiFi link every 5 s.
pub const GLASSES: bool = false;

impl Hub {
    pub fn new(notify: Notify) -> Self {
        let rssi = env_var("PRESENCE_RSSI").and_then(|v| v.parse().ok()).unwrap_or(-85.0);
        let ports = link::list_ports();
        let port = link::usb_port().unwrap_or_default();
        let mut hub = Self {
            voice_mode: false,
            chat_state: ChatState::default(),
            chat_out: vec![],
            devices: crate::devices::watch(notify.clone()),
            presence: if GLASSES { Presence::spawn(notify.clone(), rssi) } else { Presence::off(rssi) },
            ai: assistant::load_config().map(|c| assistant::Assistant::spawn(c, notify.clone())),
            notify,
            session_env: String::new(),
            ports,
            port,
            link: None,
            info: None,
            ping_sent: BTreeMap::new(),
            ping_ms: None,
            ping_seq: 0,
            last_poll: Instant::now(),
            last_rx: None,
            connected_at: None,
            vp_sent: false,
            corrupt: 0,
            near: presence::State::Unknown,
            last_wifi_try: None,
            aps: vec![],
            wifi_scanning: false,
            wifi: None,
            ble: vec![],
            ble_scanning: false,
            ble_adv: false,
            chat: vec![],
            ai_status: None,
            listen: Listen::Idle,
            ears: Default::default(),
            kws: [None, None],
            kws_failed: [false, false],
            kws_woke: false,
            wake_at: None,
            seg: [None, None],
            seg_rhythm: Default::default(),
            seg_tried: [false, false],
            pick: Default::default(),
            laptop_mic: None,
            lan: None,
            claim_wait: None,
            nr: Default::default(),
            live: VecDeque::new(),
            last_audio: None,
            glasses_audio: false,
            cam_until: None,
            pending: None,
            mark_id: 0,
            chime: chime(),
            voice: None,
            voice_saved: 0,
            last_spoken: None,
            local_say: None,
            say_bytes: 0,
            say_glasses: false,
            say_ack: false,
            glasses_saying: false,
            enroll: None,
            resume: None,
            barge: None,
            barge_id: 0,
            barge_early: false,
            barge_cut: false,
            usd: 0.0,
            searches: 0,
            log: VecDeque::new(),
            notice: None,
            started: Instant::now(),
            scan: None,
            pair: None,
            mic_tried: None,
            mic_name: String::new(),
            mic_default: String::new(),
            mic_peak: None,
            mic_window: None,
            mic_searched: vec![],
            mic_search: None,
            mic_suggest: None,
            mic_err: None,
        };
        hub.open_laptop_mic();
        match sora_core::claim::Lan::start("laptop") {
            Ok(l) => hub.lan = Some(l),
            Err(e) => hub.log(e),
        }
        if !hub.port.is_empty() {
            let p = hub.port.clone();
            hub.connect(p);
        }
        hub
    }

    // ---------------- commands ----------------

    pub fn connect(&mut self, port: String) {
        self.port = port;
        self.link = None;
        self.glasses_audio = false;
        self.connected_at = None;
        match Link::open(&self.port, self.notify.clone()) {
            Ok(l) => {
                self.log(format!("terhubung ke {} @ {} baud", self.port, BAUD));
                self.link = Some(l);
                // Only probe: the board may still be booting, and a full burst arrives as CRC garbage.
                self.connected_at = Some(Instant::now());
                self.vp_sent = false;
                self.send(Request::GetInfo);
            }
            Err(e) => {
                self.log(format!("gagal konek: {e}"));
                self.notice = Some(format!("notice.board_error|{e}"));
            }
        }
    }

    /// Reconnect in the background: a failure here is not the user's action, so no alert.
    fn connect_auto(&mut self, port: String) {
        self.port = port;
        self.link = None;
        self.glasses_audio = false;
        self.connected_at = None;
        match Link::open(&self.port, self.notify.clone()) {
            Ok(l) => {
                self.log(format!("terhubung ke {} @ {} baud", self.port, BAUD));
                self.link = Some(l);
                self.connected_at = Some(Instant::now());
                self.vp_sent = false;
                self.send(Request::GetInfo);
            }
            Err(e) => self.log(format!("gagal konek otomatis: {e}")),
        }
    }

    pub fn disconnect(&mut self) {
        self.link = None;
        self.log("diputus");
    }

    pub fn reset_board(&mut self) {
        if let Some(l) = self.link.as_mut() {
            l.hard_reset();
            self.log("board di-reset");
        }
    }

    pub fn refresh_ports(&mut self) {
        self.ports = link::list_ports();
    }

    pub fn clear_notice(&mut self) {
        self.notice = None;
    }

    fn chat_ev(&mut self, kind: &'static str, id: u32, text: &str, turns: &str) {
        let session = self.chat_state.session.clone();
        self.chat_out.push(ChatEv { kind, session, id, text: text.into(), turns: turns.into() });
    }

    /// The user's words (typed or heard) and Sora starting her reply.
    fn chat_user(&mut self, text: &str) {
        let c = &mut self.chat_state;
        let u = c.next;
        (c.next, c.reply, c.replying, c.stopped, c.failed) = (u + 2, u + 1, true, false, false);
        c.shown.clear();
        self.chat_ev("user", u, text, "");
        self.chat_ev("start", u + 1, "", "");
    }

    /// The chat page's events since the last call.
    pub fn take_chat(&mut self) -> Vec<ChatEv> {
        std::mem::take(&mut self.chat_out)
    }

    /// A photo or file for the next typed message.
    pub fn attach(&mut self, name: String, mime: String, bytes: Vec<u8>) {
        if let Ok(a) = &self.ai {
            a.send(Job::Attach { name, mime, bytes });
        }
    }

    /// Continue the stored conversation `id`.
    pub fn open_session(&mut self, id: String) {
        if let Ok(a) = &self.ai {
            a.send(Job::Open { id });
        }
    }

    /// Read a reply aloud once.
    pub fn speak(&mut self, text: String) {
        if let Ok(a) = &self.ai {
            a.send(Job::Speak { text });
        }
    }

    /// Stop the reply being written or spoken.
    pub fn stop(&mut self) {
        if let Ok(a) = &self.ai {
            a.cancel.store(true, std::sync::atomic::Ordering::Relaxed);
            self.chat_state.stopped = self.chat_state.replying;
        }
    }

    /// Voice mode on: listen now, no wake word. Off: back to text mode, speech ignored.
    pub fn voice(&mut self, on: bool) {
        self.voice_mode = on;
        if on {
            self.wake_at = Some(Instant::now());
            if self.listen != Listen::Busy {
                self.listen = Listen::Awake(Instant::now() + LISTEN_FOR);
            }
        } else if self.listen != Listen::Busy {
            self.listen = Listen::Idle;
        }
        self.chat_ev("mode", 0, if on { "voice" } else { "text" }, "");
    }

    /// Voice mode ends with the talk (silence, "makasih", Sora closing it).
    fn end_voice(&mut self) {
        if std::mem::take(&mut self.voice_mode) {
            self.chat_ev("mode", 0, "text", "");
        }
    }

    /// A typed command (gets a photo from this moment if the camera is up).
    pub fn send_text(&mut self, text: String) {
        if text.trim().is_empty() || self.listen == Listen::Busy {
            return;
        }
        self.chat_user(&text);
        self.chat.push(ChatItem { kind: ChatKind::User, text: text.clone(), photo: None });
        let mark = self.mark_at(0.0);
        if let Ok(a) = &self.ai {
            a.speak_on_glasses(self.link.is_some() && !self.passive());
            a.send(Job::Text { text, mark });
            self.listen = Listen::Busy;
        }
    }

    /// Typing started: wake the camera so the command gets a fresh photo.
    pub fn typing(&mut self) {
        self.cam_wake_for(CAM_IDLE);
    }

    pub fn reset_chat(&mut self) {
        self.chat.clear();
        if let Ok(a) = &self.ai {
            a.send(Job::Reset);
        }
    }

    pub fn set_speak(&mut self, on: bool) {
        if let Ok(a) = &self.ai {
            a.speak.store(on, std::sync::atomic::Ordering::Relaxed);
        }
    }

    pub fn start_enroll(&mut self) {
        if let Ok(a) = &self.ai {
            a.send(Job::EnrollStart);
            self.enroll = Some(0);
            self.pending = None;
        }
    }

    pub fn forget_voice(&mut self) {
        if let Ok(a) = &self.ai {
            a.send(Job::ForgetVoice);
        }
    }

    /// The owner's voiceprint from the account (`Voiceprint::to_json`): no recording on this computer.
    pub fn set_voiceprint(&mut self, json: &str) {
        let Some(v) = speaker::Voiceprint::from_json(json) else { return self.log("voiceprint dari akun rusak") };
        if let Ok(a) = &self.ai {
            self.enroll = None;
            a.send(Job::SetVoiceprint(v));
        }
    }

    pub fn set_threshold(&mut self, t: f32) {
        self.voice = Some(t);
        if let Ok(a) = &self.ai {
            a.send(Job::SetThreshold(t));
        }
    }

    /// Keep the camera awake for at least `secs` (e.g. to aim it).
    pub fn look(&mut self, secs: u64) {
        self.cam_wake_for(Duration::from_secs(secs));
    }

    /// Re-reads .env (after the user filled in missing keys).
    pub fn reload_env(&mut self) {
        self.ai = assistant::load_config_or(&self.session_env).map(|c| assistant::Assistant::spawn(c, self.notify.clone()));
    }

    /// Signed in: `env` (built-in settings + session keys) runs the assistant through the server when this
    /// computer has no .env of its own.
    pub fn set_session_env(&mut self, env: String) {
        if env != self.session_env {
            self.session_env = env;
            self.reload_env();
        }
    }

    pub fn wifi_scan(&mut self) {
        self.wifi_scanning = true;
        self.send(Request::WifiScan);
    }

    pub fn wifi_connect(&mut self, ssid: String, password: String) {
        self.wifi = Some(WifiStatus::Connecting);
        self.send(Request::WifiConnect { ssid, password });
    }

    pub fn wifi_disconnect(&mut self) {
        self.send(Request::WifiDisconnect);
    }

    pub fn ble_scan(&mut self) {
        self.ble_scanning = true;
        self.send(Request::BleScan { seconds: 5 });
    }

    pub fn ble_advertise(&mut self, on: bool) {
        self.send(Request::BleAdvertise(on));
    }

    // ---------------- view ----------------

    pub fn view(&self) -> View {
        let alive = self.last_rx.is_some_and(|t| t.elapsed() < Duration::from_secs(5));
        let seen = self.presence.seen();
        let recent = self.live.iter().rev().take(protocol::MIC_RATE as usize / 10);
        let n = recent.len().max(1) as f32;
        let rms = (recent.map(|&v| (v as f32).powi(2)).sum::<f32>() / n).sqrt();
        let per = self.live.len().div_ceil(300).max(1);
        let s: Vec<i16> = self.live.iter().copied().collect();
        let wave = s.chunks(per).map(|c| c.iter().map(|v| v.unsigned_abs()).max().unwrap_or(0) as f32 / 32768.0).collect();
        let ai = match &self.ai {
            Err(missing) => AiView { missing: missing.clone(), ..Default::default() },
            Ok(a) => {
                let wake = a.cfg.wake.clone();
                let stt = match &a.cfg.stt {
                    assistant::Stt::Local(_) => "LOCAL (Whisper di PC)".to_string(),
                    assistant::Stt::Api(e) => format!("{} · {}", e.provider, e.model),
                };
                let tts = a.cfg.tts.as_ref().map_or("NONE".to_string(), |e| format!("{} · {}", e.provider, e.model));
                let lines = assistant::enroll_lines(&wake, "id") /* shortcut: desktop has no app language yet */;
                AiView {
                    missing: vec![],
                    env_path: assistant::ENV_PATH.into(),
                    listen: match self.listen {
                        Listen::Idle => ListenView::Idle,
                        Listen::Checking => ListenView::Checking,
                        Listen::Awake(_) => ListenView::Awake,
                        Listen::Busy => ListenView::Busy,
                    },
                    status: self.ai_status.clone(),
                    providers: format!("LLM: {} · {}  |  STT: {stt}  |  TTS: {tts}", a.cfg.llm.provider, a.cfg.llm.model),
                    usd: self.usd,
                    searches: self.searches,
                    speak: a.cfg.tts.is_some().then(|| a.speak.load(std::sync::atomic::Ordering::Relaxed)),
                    voice: self.voice,
                    voice_saved: self.voice_saved,
                    enroll: self.enroll.map(|n| (n + 1, lines.len(), lines[n.min(lines.len() - 1)].clone())),
                    standalone: self.info.as_ref().map(|i| i.assistant.clone()).unwrap_or_default(),
                    wake,
                }
            }
        };
        View {
            scan: self.scan.clone(),
            devices: self.devices.lock().unwrap().clone(),
            pair: self.pair.clone(),
            ports: self.ports.iter().cloned().chain(seen.ip.map(link::wifi_name)).collect(),
            port: self.port.clone(),
            link: self.link.as_ref().map(|l| LinkView { alive, wifi: l.is_wifi(), ping_ms: self.ping_ms, corrupt: self.corrupt }),
            presence: PresenceView {
                state: match self.near {
                    presence::State::Near => "near",
                    presence::State::Away => "away",
                    presence::State::Unknown => "unknown",
                }
                .into(),
                rssi: seen.rssi,
                threshold: self.presence.threshold,
                error: seen.error.clone(),
                ip: seen.ip.map(|i| i.to_string()),
            },
            info: self.info.clone(),
            ai,
            chat: self.chat.clone(),
            cam_awake: self.cam_awake(),
            mic: MicView { speaking: self.speaking(), voice: self.nr.voice, rms, level: ((rms.max(1.0).log10() - 1.5) / 3.0).clamp(0.0, 1.0), wave },
            aps: self.aps.clone(),
            wifi_scanning: self.wifi_scanning,
            wifi: self.wifi.clone(),
            ble: self.ble.clone(),
            ble_scanning: self.ble_scanning,
            ble_adv: self.ble_adv,
            log: self.log.iter().cloned().collect(),
            notice: self.notice.clone(),
            heard: assistant::LAST_HEARD.lock().unwrap().clone(),
            heard_id: assistant::HEARD_SEQ.load(std::sync::atomic::Ordering::SeqCst),
            speak_level: assistant::speak_level(),
            mic_suggest: self.mic_suggest.clone(),
        }
    }

    // ---------------- internals ----------------

    fn log(&mut self, s: impl Into<String>) {
        let t = self.started.elapsed().as_secs_f32();
        let line = format!("{t:8.1}s  {}", s.into());
        eprintln!("{line}"); // also to stderr, so a terminal or log file shows it without the UI
        self.log.push_back(line);
        while self.log.len() > 400 {
            self.log.pop_front();
        }
    }

    fn send(&mut self, r: Request) {
        // Unpaired glasses answer only Ping/GetInfo; anything else would just earn an error.
        if self.info.as_ref().is_some_and(|i| !i.paired) && !matches!(r, Request::Ping(_) | Request::GetInfo) {
            return;
        }
        let Some(l) = self.link.as_mut() else { return };
        if let Err(e) = l.send(&r) {
            self.log(format!("kirim gagal: {e}"));
            self.link = None;
        }
    }

    /// The owner's voiceprint (enrolled from the glasses' mic) to the glasses, for their own owner check.
    fn send_voiceprint(&mut self) {
        let json = speaker::load_voiceprint().map(|v| v.to_json()).unwrap_or_default();
        self.send(Request::SetVoiceprint(json));
    }

    /// No reply on this link yet: the board may still be booting, so only GetInfo is safe.
    fn awaiting_board(&self) -> bool {
        self.connected_at.is_some_and(|c| self.last_rx.is_none_or(|t| t < c))
    }

    fn ping(&mut self) {
        self.ping_seq += 1;
        self.ping_sent.insert(self.ping_seq, Instant::now());
        self.send(Request::Ping(self.ping_seq));
    }

    /// Glasses out of Bluetooth range: they run Sora themselves; the computer only watches.
    fn passive(&self) -> bool {
        self.near == presence::State::Away
    }

    pub fn poll(&mut self) {
        let mut events = vec![];
        if let Some(l) = &self.link {
            while let Ok(e) = l.rx.try_recv() {
                events.push(e);
            }
        }
        let mut ai_events = vec![];
        if let Ok(a) = &self.ai {
            while let Ok(e) = a.rx.try_recv() {
                ai_events.push(e);
            }
        }
        for e in ai_events {
            self.ai_event(e);
        }
        if let Ok(a) = &self.ai {
            // the glasses' camera while they are linked and have one, then the computer's own (checked, not assumed)
            let alive = self.last_rx.is_some_and(|t| t.elapsed() < Duration::from_secs(5));
            let glasses = alive && self.info.as_ref().is_some_and(|i| i.camera_sensor.is_some());
            // the webcam is looked up when Sora wants a photo (`camera_sources`), never polled
            *a.cams.lock().unwrap() = if glasses { vec!["kacamata"] } else { vec![] };
        }
        let laptop: Vec<Vec<i16>> = self.laptop_mic.as_ref().map(|m| m.try_iter().collect()).unwrap_or_default();
        for s in laptop.into_iter().filter(|s| !s.is_empty()) {
            self.on_audio(ears::LAPTOP, s);
        }
        // Sora isn't voice-first: the laptop mic is open only in voice mode or while recording the owner's voice
        let wants_mic = self.voice_mode || self.enroll.is_some();
        if !wants_mic && self.laptop_mic.is_some() {
            self.close_laptop_mic();
        }
        if wants_mic {
            self.watch_mic();
        }
        // asked for (or a mic plugged in / first granted while asked for): open it then
        if wants_mic
            && self.laptop_mic.is_none()
            && !self.devices.lock().unwrap().mics.is_empty()
            && self.mic_tried.is_none_or(|t| t.elapsed() > Duration::from_secs(5))
        {
            self.open_laptop_mic();
        }
        if let Some((ear, u)) = self.pick.expire(Instant::now()) {
            self.on_utterance(ear, u);
        }
        if let Some(l) = &self.lan {
            l.tick();
        }
        if self.claim_wait.as_ref().is_some_and(|w| w.4.elapsed() >= sora_core::claim::WINDOW) {
            let (pcm, photo, score, end, at) = self.claim_wait.take().unwrap();
            if let Some(v) = self.lan.as_ref().map(|l| l.verdict(score, end)) {
                self.log(v);
            }
            if self.lan.as_ref().is_some_and(|l| l.beaten(score, end, at)) {
                self.log("🤝 perangkat lain lebih dekat ke pengguna, dia yang menjawab");
                self.listen = Listen::Idle;
                self.wake_at = None;
                self.pending = None; // what followed belongs to that conversation too
            } else {
                self.command(pcm, photo);
            }
        }
        for e in events {
            match e {
                Event::Msg(r) => self.handle(r),
                Event::Corrupt => self.corrupt += 1,
                Event::Closed(e) => {
                    self.log(format!("koneksi putus: {e}"));
                    self.link = None;
                    self.glasses_audio = false;
                }
            }
        }
        let state = self.presence.update();
        if state != self.near {
            match state {
                presence::State::Away => {
                    self.log("🚶 kacamata di luar jangkauan Bluetooth → komputer mundur, Sora jalan mandiri di kacamata");
                    self.listen = Listen::Idle;
                    self.wake_at = None;
                    self.cam_until = None;
                }
                presence::State::Near => self.log("📶 kacamata dekat lagi → komputer jadi otak"),
                presence::State::Unknown => {}
            }
            self.near = state;
        }
        // No cable: reach the glasses over WiFi at the address in their beacon.
        if GLASSES && self.link.is_none() && !self.passive() && self.last_wifi_try.is_none_or(|t| t.elapsed() > Duration::from_secs(5)) {
            self.last_wifi_try = Some(Instant::now());
            let usb = link::usb_port();
            // A beacon older than 5 s means the board is off: its IP is stale, don't dial it.
            let seen = self.presence.seen();
            let fresh = seen.ip.filter(|_| seen.last.is_some_and(|t| t.elapsed() < Duration::from_secs(5)));
            if let Some(p) = usb.or_else(|| fresh.map(link::wifi_name)) {
                self.connect_auto(p);
            }
        }
        // Passive (glasses away): send nothing at all — any request would make them stand by again.
        if self.link.is_some() && !self.passive() && self.last_poll.elapsed() > Duration::from_secs(2) {
            self.last_poll = Instant::now();
            self.send(Request::GetInfo);
            if !self.awaiting_board() {
                self.ping();
                // Mic is always on; this also restarts it (and a watching camera) after a board reset or reconnect.
                if self.last_audio.is_none_or(|t| t.elapsed() > Duration::from_millis(1500)) {
                    self.send(Request::Mic(true));
                }
                if self.cam_awake() {
                    self.cam_watch(); // idempotent; brings the camera back after a board reset
                }
            }
        }
        if self.speaking() {
            self.cam_until = self.cam_until.map(|t| t.max(Instant::now() + CAM_IDLE));
        }
        if self.cam_until.is_some_and(|t| Instant::now() > t) {
            self.cam_until = None;
            self.send(Request::CamWatch(false));
        }
        if let Listen::Awake(until) = self.listen {
            if self.speaking() {
                self.listen = Listen::Awake(until.max(Instant::now() + LISTEN_FOR));
            } else if Instant::now() > until {
                self.listen = Listen::Idle;
                self.wake_at = None;
                self.kws_woke = false;
                self.end_voice(); // silence until the window ran out ends voice mode
            }
        }
    }

    /// The laptop's own mic, when it has one (checked, never assumed): the system's default, or the input the user
    /// chose for that default when it heard nothing.
    fn open_laptop_mic(&mut self) {
        self.mic_tried = Some(Instant::now());
        let default = self.devices.lock().unwrap().mics.first().cloned().unwrap_or_default();
        match crate::mic::spawn(self.notify.clone(), crate::mic::Pref::load().pick(&default)) {
            Ok((rx, desc, name, peak)) => {
                self.laptop_mic = Some(rx);
                (self.mic_name, self.mic_default, self.mic_peak, self.mic_window) = (name, default, Some(peak), None);
                self.mic_err = None;
                self.log(format!("🎙 mic laptop: {desc}"));
            }
            Err(e) if self.mic_err.as_ref() == Some(&e) => {}
            Err(e) => {
                self.log(format!("mic laptop tidak tersedia: {e}"));
                self.mic_err = Some(e);
            }
        }
    }

    /// Dropping the receiver ends the capture thread (its keep-alive send fails), which closes the device.
    fn close_laptop_mic(&mut self) {
        self.laptop_mic = None;
        (self.mic_peak, self.mic_window, self.mic_tried) = (None, None, None);
        self.log("🎙 mic laptop ditutup");
    }

    /// Follows the system's default mic when it changes, and notices one that hears nothing at all (an empty jack):
    /// then offers an input that does hear the room. Never swaps by itself: a silent mic may be muted on purpose.
    fn watch_mic(&mut self) {
        let default = self.devices.lock().unwrap().mics.first().cloned().unwrap_or_default();
        if self.laptop_mic.is_some() && default != self.mic_default {
            self.log(format!("🎙 mic bawaan sistem berganti: {default}"));
            self.laptop_mic = None;
            self.mic_suggest = None;
            self.open_laptop_mic();
            return;
        }
        if let Some(found) = self.mic_search.as_ref().and_then(|rx| rx.try_recv().ok()) {
            self.mic_search = None;
            if let Some(c) = crate::mic::candidate(&found) {
                self.log(format!("🎙 {} tidak menangkap suara; {c} menangkap", self.mic_name));
                self.mic_suggest = Some((self.mic_name.clone(), c));
            }
        }
        let Some(peak) = &self.mic_peak else { return };
        let p = f32::from_bits(peak.swap(0, std::sync::atomic::Ordering::Relaxed));
        let (start, max) = self.mic_window.get_or_insert((Instant::now(), 0.0));
        *max = max.max(p);
        if start.elapsed() < Duration::from_secs(5) {
            return;
        }
        let dead = *max < crate::mic::DEAD;
        self.mic_window = None;
        if !dead {
            self.mic_suggest = None; // unmuted, or plugged in: it hears again
            return;
        }
        // Linux: enumerating inputs opens every ALSA PCM (devices.rs); the default there is the sound server's.
        let searchable = cfg!(not(target_os = "linux")) && self.mic_search.is_none() && self.mic_suggest.is_none();
        if searchable && !self.mic_searched.contains(&self.mic_name) && !crate::mic::Pref::load().ignore.contains(&self.mic_name) {
            self.mic_searched.push(self.mic_name.clone());
            let (tx, rx) = std::sync::mpsc::channel();
            let (skip, notify) = (self.mic_name.clone(), self.notify.clone());
            std::thread::spawn(move || {
                let _ = tx.send(crate::audio::input_peaks(&skip));
                notify();
            });
            self.mic_search = Some(rx);
        }
    }

    /// The user took the offered input: used while the system's default stays the dead one, and remembered.
    pub fn use_mic(&mut self, name: String) {
        let mut p = crate::mic::Pref::load();
        (p.when, p.instead) = (self.mic_default.clone(), name);
        p.save();
        self.mic_suggest = None;
        self.laptop_mic = None;
        self.open_laptop_mic();
    }

    /// The user keeps the silent mic (muted on purpose): never offered again for it.
    pub fn keep_mic(&mut self) {
        let mut p = crate::mic::Pref::load();
        if !p.ignore.contains(&self.mic_name) {
            p.ignore.push(self.mic_name.clone());
        }
        p.save();
        self.mic_suggest = None;
    }

    fn handle(&mut self, r: Response) {
        self.last_rx = Some(Instant::now());
        match r {
            Response::Pong(n) => {
                if let Some(t) = self.ping_sent.remove(&n) {
                    self.ping_ms = Some(t.elapsed().as_secs_f32() * 1000.0);
                }
                self.ping_sent.retain(|_, t| t.elapsed() < Duration::from_secs(5));
            }
            Response::Info(i) => {
                if let Ok(a) = &self.ai {
                    let s = format!(
                        "perangkat: kacamata Sora {} terhubung ke komputer, suhu chip {}, menyala {}, kamera {}, kartu SD untuk menyimpan foto",
                        i.chip,
                        i.temp_c.map_or("-".into(), |t| format!("{t:.0} °C")),
                        fmt_uptime(i.uptime_ms),
                        i.camera_sensor.clone().unwrap_or_else(|| "tidak terdeteksi".into()),
                    );
                    let s = match &i.phone {
                        Some(p) => format!("{s}; HP \"{p}\" terhubung ke kacamata (tools HP tersedia)"),
                        None => format!("{s}; HP tidak terhubung"),
                    };
                    if let Ok(mut g) = a.sysinfo.lock() {
                        *g = s;
                    }
                    *a.location.lock().unwrap() = i.location;
                    if i.phone.is_none() {
                        a.phone_tools.lock().unwrap().clear();
                    }
                }
                if i.phone.is_some() {
                    self.send(Request::ExtraTools); // refresh what the phone offers
                }
                let was_unpaired = self.info.as_ref().is_some_and(|o| !o.paired);
                if !i.paired && !was_unpaired {
                    self.notice = Some(UNPAIRED_NOTICE.into());
                } else if i.paired && was_unpaired && self.notice.as_deref() == Some(UNPAIRED_NOTICE) {
                    self.notice = None;
                }
                self.info = Some(i);
                // First Info on this link: the board is up, so the voiceprint can go now (not while unpaired:
                // `send` drops it, and it would never be retried).
                if !self.vp_sent && self.info.as_ref().is_some_and(|i| i.paired) {
                    self.vp_sent = true;
                    self.send_voiceprint();
                }
            }
            Response::WifiScan(aps) => {
                self.wifi_scanning = false;
                self.log(format!("wifi scan: {} AP", aps.len()));
                self.aps = aps;
            }
            Response::Wifi(s) => {
                self.log(format!("wifi: {s:?}"));
                self.wifi = Some(s);
            }
            Response::BleScan(d) => {
                self.ble_scanning = false;
                self.log(format!("ble scan: {} perangkat", d.len()));
                self.ble = d;
            }
            Response::BleAdvertising(on) => self.ble_adv = on,
            Response::ExtraTools(json) => {
                if let Ok(a) = &self.ai {
                    *a.phone_tools.lock().unwrap() = serde_json::from_str(&json).unwrap_or_default();
                }
            }
            Response::ExtraResult { id, ok, text } => {
                if let Ok(a) = &self.ai {
                    let _ = a.extra.send((id, ok, text));
                }
            }
            Response::Ok => {}
            Response::Audio(_) if self.passive() => {}
            Response::Audio(b) => {
                self.last_audio = Some(Instant::now());
                let s: Vec<i16> = b.chunks_exact(2).map(|c| i16::from_le_bytes([c[0], c[1]])).collect();
                if !self.glasses_audio {
                    self.glasses_audio = true;
                    self.log(format!("🎙 mic kacamata mengalir (peak {})", levels(&s).0));
                }
                self.on_audio(ears::GLASSES, s);
            }
            // BOOT button = "wake" without saying the wake word (like tapping the mic icon).
            Response::Button(true) => {
                if self.ai.is_ok() && self.listen == Listen::Idle && !self.passive() {
                    self.wake(true);
                }
            }
            Response::Button(false) => {}
            Response::Photo { jpeg, saved, .. } => {
                if let Some(Err(e)) = &saved {
                    self.log(format!("simpan foto ke SD gagal: {e}"));
                }
                if let Ok(a) = &self.ai {
                    let _ = a.photo.send(Ok((jpeg, saved)));
                }
            }
            Response::Error(e) if e == "kacamata belum dipasangkan" => {} // already shown once via Info.paired
            // A corrupt request frame the board managed to answer: the link resyncs, no user-facing error.
            Response::Error(e) if e == "frame rusak (CRC)" => {
                self.corrupt += 1;
                self.log("[board] frame rusak (CRC) — disinkronkan");
            }
            Response::Error(e) => {
                self.log(format!("error dari board: {e}"));
                self.notice = Some(format!("notice.board_error|{e}"));
                self.wifi_scanning = false;
                self.ble_scanning = false;
            }
            Response::Log(s) => self.log(format!("[board] {s}")),
            Response::Scan { w, h, px } => {
                let n = self.scan.as_ref().map_or(0, |s| s.0) + 1;
                self.scan = Some((n, w, h, Arc::new(px)));
            }
            Response::PairStatus { state, text } => {
                self.log(format!("[pairing] {state}: {text}"));
                let n = self.pair.as_ref().map_or(0, |p| p.0) + 1;
                self.pair = Some((n, state, text));
            }
        }
    }

    /// Pins on the board the full-resolution frame from `ago` seconds back (when speech ended), so the
    /// photo shows what the user was pointing at, not where the device is a second later. Nothing is
    /// transferred until a camera tool asks for it. None when the camera isn't running.
    fn mark_at(&mut self, ago: f32) -> Option<u32> {
        if !self.cam_awake() {
            return None;
        }
        self.mark_id += 1;
        let id = self.mark_id;
        self.send(Request::CamMark { id, ago_ms: (ago * 1000.0) as u32 });
        Some(id)
    }

    /// The camera was asked to watch (it keeps full frames on the board); a mark from before it settles
    /// just finds no frame, which the board reports in its log.
    fn cam_awake(&self) -> bool {
        self.cam_until.is_some()
    }

    /// Full-resolution frames stay on the board until a tool asks for one. Mirror is re-sent every
    /// time so it survives a board reset.
    fn cam_watch(&mut self) {
        self.send(Request::CamMirror(true));
        self.send(Request::CamWatch(true));
    }

    /// Keep the camera awake for at least `d`; starts it if it was asleep (sensor standby saves battery).
    fn cam_wake_for(&mut self, d: Duration) {
        if self.passive() {
            return; // any request would pull the away glasses out of standalone
        }
        if self.cam_until.is_none() {
            self.cam_watch();
        }
        self.cam_until = Some(self.cam_until.unwrap_or(Instant::now()).max(Instant::now() + d));
    }

    /// The woken utterance goes to the worker as a command; the conversation stays open after it.
    fn command(&mut self, pcm: Vec<i16>, photo: Option<u32>) {
        if let Ok(a) = &self.ai {
            a.send(Job::Command { pcm, mark: photo });
            self.resume = Some(Listen::Awake(Instant::now() + FOLLOW_UP_FOR));
            self.listen = Listen::Busy;
        }
    }

    fn speaking(&self) -> bool {
        self.ears.iter().any(Vad::speaking)
    }

    /// The reply is coming out of a speaker right now, so cutting it off discards something heard.
    /// While it is still being thought up there is nothing to barge in on: the glasses flag covers
    /// `Out::Say`..`Out::SayEnd`, the laptop its own loudness meter.
    fn reply_audible(&self) -> bool {
        self.glasses_saying || assistant::speak_level() > 0.0
    }

    /// While the reply plays on speakers, a plain mic hears Sora itself and the voiceprint is the only
    /// separator (any-speech trust made Sora cut itself). The laptop mic is echo-cancelled in the app
    /// (`sora_core::aec`, Silero > 0.5 on 0–1% of the reply's echo), so there any speech is the user; the glasses' mic has no AEC.
    /// Not before the canceller has heard ~3 s of the speaker (`aec::warmed`): until then the voiceprint decides.
    fn trusted(&self, ear: usize) -> bool {
        ear == ears::LAPTOP && sora_core::aec::warmed()
    }

    /// Mic audio from one ear (the glasses' stream, or the laptop's own mic).
    fn on_audio(&mut self, ear: usize, s: Vec<i16>) {
        if assistant::speak_level() > 0.0 {
            self.last_spoken = Some(Instant::now());
        }
        // The meter shows the glasses' mic; the laptop's only while the glasses send nothing.
        if ear == ears::GLASSES || self.last_audio.is_none_or(|t| t.elapsed() > Duration::from_millis(1500)) {
            // Denoised audio feeds only the meter: RNNoise also dims this mic's voice, which kept the
            // VAD (and so the wake word) from ever triggering. Whisper copes with the raw noise.
            self.live.extend(self.nr.push(&s));
            while self.live.len() > MIC_RATE as usize * 3 {
                self.live.pop_front();
            }
        }
        if self.ai.is_err() {
            return;
        }
        // Wake word on the raw stream: the ack plays now, not after the utterance's tail and Whisper.
        if self.kws[ear].is_none() && !self.kws_failed[ear] {
            let telinga = if ear == ears::GLASSES { "kacamata" } else { "laptop" };
            match crate::wake::WakeDetector::load() {
                Ok(k) => {
                    self.kws[ear] = Some(k);
                    self.log(format!("👂 wake ONNX aktif (telinga {telinga})"));
                }
                Err(e) => {
                    self.kws_failed[ear] = true;
                    self.log(format!("👂 wake ONNX gagal (telinga {telinga}): {e}; bangun lewat suara mati"));
                }
            }
        }
        let hit = self.kws[ear].as_mut().is_some_and(|k| k.push(&s));
        if hit && !self.passive() && self.listen != Listen::Busy {
            let score = self.kws[ear].as_ref().map_or(0.0, |k| k.score());
            self.log(format!("👂 wake ONNX: {score:.2}"));
            // No trust here: the detector hears anyone say it, so the command still gets the voiceprint check.
            self.kws_woke = true;
            self.wake(true);
        }
        let was = self.speaking();
        // Silero cuts the utterance (a level gate never closes over steady noise); the energy VAD
        // still feeds `noise()`/clarity. No model: its cut is the only one.
        if self.seg[ear].is_none() && !self.seg_tried[ear] {
            self.seg_tried[ear] = true;
            let telinga = if ear == ears::GLASSES { "kacamata" } else { "laptop" };
            match crate::silero::Silero::load() {
                Ok(v) => {
                    self.seg[ear] = Some(crate::silero::Segmenter::sharing(v, std::sync::Arc::clone(&self.seg_rhythm)));
                    self.log(format!("👂 Silero segmenter aktif (telinga {telinga})"));
                }
                Err(e) => self.log(format!("👂 Silero gagal (telinga {telinga}): {e}")),
            }
        }
        let energy = self.ears[ear].push(&s);
        let done = match &mut self.seg[ear] {
            Some(g) => g.push(&s),
            None => energy,
        };
        // Wake the camera the moment speech starts: it's ready in ~0.15 s, well before the
        // utterance ends, which is when the photo is taken.
        if !was && (self.speaking() || !done.is_empty()) {
            assistant::NEW_UTTERANCE.store(true, std::sync::atomic::Ordering::SeqCst);
            self.cam_wake_for(CAM_IDLE);
        }
        // Barge-in: 1.5 s into speech while it's answering, ask whose voice it is, so a "stop / bukan
        // itu…" cuts the reply off without waiting for the sentence to end.
        // Trusted (echo-cancelled): Silero's open turn decides, 0.6 s in (pre-roll included), no voiceprint.
        let trusted = self.trusted(ear);
        let seg = self.seg[ear].as_ref().filter(|_| trusted);
        let speaking = seg.map_or_else(|| self.speaking(), |g| g.speaking());
        let (heard, need) = match seg {
            Some(g) => (g.current().len(), MIC_RATE as usize * 6 / 10),
            None => (self.ears[ear].current().len(), speaker::PART),
        };
        if !speaking {
            self.barge_early = false;
        } else if self.listen == Listen::Busy && self.reply_audible() && !self.barge_early && heard >= need {
            self.barge_early = true;
            self.barge_id += 1;
            let pcm = match self.seg[ear].as_ref().filter(|_| trusted) {
                Some(g) => g.current().to_vec(),
                None => self.ears[ear].current().to_vec(),
            };
            if let Ok(a) = &self.ai {
                a.check_barge(self.barge_id, pcm, trusted);
            }
            if let Some(g) = self.seg[ear].as_mut().filter(|_| trusted) {
                g.hold();
            }
        }
        for u in done {
            let score = ears::clarity(&u.pcm, self.ears[ear].noise());
            let other = self.ears[1 - ear].speaking();
            for (e, u) in self.pick.offer(ear, u, score, other, Instant::now()) {
                self.on_utterance(e, u);
            }
        }
    }

    fn on_utterance(&mut self, ear: usize, u: Utterance) {

        // No human voice in it (noise, a knock): Whisper turns those into "Terima kasih." Measured on the
        // mic's own clips: real speech 46–95 % voice, the "Terima kasih." hallucinations mostly 0–33 %.
        // The reply itself, heard back through the mic: with no voiceprint to tell it from the owner it was
        // answered as a command, again and again (an echo loop, seen in the log). Spoken during or just after
        // playback, without a voiceprint: dropped.
        let span = Duration::from_secs_f32(u.pcm.len() as f32 / MIC_RATE as f32 + u.tail_secs + 0.5);
        if self.voice.is_none() && self.last_spoken.is_some_and(|t| t.elapsed() < span) {
            self.log("🔇 diabaikan: suara Sora sendiri (gema)");
            return;
        }
        // The Silero segmenter already opened this utterance on 3 speech frames, so this only catches
        // something the gate on a whole clip disagrees with; without the model the RNNoise share gate
        // below stays the fallback.
        let telinga = if ear == ears::GLASSES { "kacamata" } else { "laptop" };
        let detik = u.pcm.len() as f32 / MIC_RATE as f32;
        if let Some(v) = &mut self.seg[ear] {
            let prob = v.prob(&u.pcm);
            if prob < 0.5 {
                let (peak, rms) = levels(&u.pcm);
                self.log(format!(
                    "🔇 diabaikan: bukan suara orang (VAD {prob:.2}, {telinga}, {detik:.1} s, peak {peak}, rms {rms})"
                ));
                return;
            }
        } else {
            let share = crate::denoise::voice_share(&u.pcm);
            if share < MIN_VOICE_SHARE {
                let (peak, rms) = levels(&u.pcm);
                self.log(format!(
                    "🔇 diabaikan: bukan suara orang ({:.0}% suara, telinga {telinga}, {detik:.1} s, peak {peak}, rms {rms})",
                    share * 100.0
                ));
                return;
            }
        }
        // The reply follows the winning ear: out of the glasses' speaker when they heard it and are linked.
        if let Ok(a) = &self.ai {
            a.speak_on_glasses(ear == ears::GLASSES && self.link.is_some() && !self.passive());
        }
        if ear == ears::LAPTOP {
            self.log("🎙 didengar lewat mic laptop");
        }
        if let (Some(_), Ok(a)) = (self.enroll, &self.ai) {
            a.send(Job::Enroll(u.pcm));
            return;
        }
        // How close this utterance's audio got to the wake threshold, per ear.
        let max = self.kws[ear].as_mut().map(|k| k.take_max());
        if let Some(max) = max {
            self.log(format!("👂 skor wake maks {max:.2}"));
        }
        let photo = self.mark_at(u.tail_secs);
        // The words that cut the reply off: the owner is already proven, so no noise or voiceprint gate;
        // sent once the cancelled job has wound down (`flush_barge`).
        if std::mem::take(&mut self.barge_cut) {
            self.barge = Some((0, u.pcm, photo, Some(true)));
            self.flush_barge();
            return;
        }
        // text mode (the chat's default): no wake word, speech is ignored until the mic button
        if self.listen == Listen::Idle && !self.voice_mode {
            return;
        }
        if self.listen == Listen::Idle && self.ai.is_ok() {
            if let Ok(a) = &self.ai {
                a.new_session();
            }
            if std::mem::take(&mut self.kws_woke) {
                // The detector already acked this phrase: no Whisper wake check, it's a command. Tell the other
                // brains how clearly we heard it; wait for theirs only if there are any.
                let (score, end) = (ears::clarity(&u.pcm, self.ears[ear].noise()), sora_core::claim::ended_ms(u.tail_secs));
                if self.lan.as_ref().is_some_and(|l| l.claim(score, end)) {
                    self.listen = Listen::Checking;
                    self.claim_wait = Some((u.pcm, photo, score, end, Instant::now()));
                } else {
                    self.command(u.pcm, photo);
                }
                return;
            }
            // Not acked by the detector: not for Sora. A Whisper wake check here sent everything the owner said
            // all day to the provider (56 billed checks in one session); without the model, voice wake is off.
            return;
        }
        let Ok(a) = &self.ai else { return };
        let mut noisy = None;
        match self.listen {
            Listen::Idle => unreachable!("handled above"),
            Listen::Checking => self.pending = Some((u.pcm, photo)),
            Listen::Awake(_) => {
                // A noisy follow-up (another voice, TV) must say the wake word again: the voiceprint
                // false-accepts there (0.64 seen), and the window is long enough to catch it all.
                let score = ears::clarity(&u.pcm, self.ears[ear].noise());
                let acked = std::mem::take(&mut self.kws_woke); // the detector already heard it
                if !acked && needs_wake_word(score) && !trusted_after_wake(self.wake_at, Instant::now()) {
                    noisy = Some(score);
                    a.send(Job::Wake { pcm: u.pcm, mark: photo });
                } else {
                    a.send(Job::Command { pcm: u.pcm, mark: photo });
                }
                self.resume = Some(self.listen);
                self.listen = Listen::Busy;
            }
            // Spoken while it was answering: if it is the owner, the answer is cancelled and this
            // becomes the next command (sent once the cancelled job has wound down, see `flush_barge`).
            Listen::Busy => {
                // Nothing is playing yet: this is the tail of the command just sent, not an interruption.
                if !self.reply_audible() {
                    self.log(format!("🔇 diabaikan saat Sora menjawab: {detik:.1} s"));
                    return;
                }
                self.barge_id += 1;
                a.check_barge(self.barge_id, u.pcm.clone(), self.trusted(ear));
                self.barge = Some((self.barge_id, u.pcm, photo, None));
            }
        }
        if let Some(score) = noisy {
            self.log(format!("🌀 berisik (snr {score:.1}x): wake word wajib"));
        }
    }

    /// Sends the interrupting utterance as a command once its owner verdict is in and the cancelled
    /// job has finished (the two arrive in either order).
    fn flush_barge(&mut self) {
        match self.barge.as_ref().map(|b| b.3) {
            Some(Some(false)) => self.barge = None,
            Some(Some(true)) if self.listen != Listen::Busy => {
                let (_, pcm, photo, _) = self.barge.take().unwrap();
                if let Ok(a) = &self.ai {
                    a.send(Job::Command { pcm, mark: photo });
                    self.resume = Some(Listen::Awake(Instant::now() + FOLLOW_UP_FOR));
                    self.listen = Listen::Busy;
                }
            }
            _ => {}
        }
    }

    fn wake(&mut self, chime: bool) {
        if chime {
            let ack = self.ai.as_ref().ok().map(|a| assistant::ack_path(&a.cfg.voice)).filter(|p| p.exists());
            // Sora's own "hm?" (24 kHz PCM) when recorded, else the two-tone chime; silent without a speaker.
            let clip = ack.and_then(|p| std::fs::read(p).ok()).unwrap_or_else(|| self.chime.clone());
            // Same speaker as the reply: one speaker sounds, never both.
            if self.link.is_some() && !self.passive() {
                self.say_clip(&clip);
            } else {
                assistant::play_clip(clip);
            }
            self.wake_at = Some(Instant::now());
        }
        self.listen = Listen::Awake(Instant::now() + if chime { LISTEN_FOR } else { FOLLOW_UP_FOR });
    }

    /// A reply chunk the worker routed to the glasses: out over the link now, or on this computer's
    /// speaker if the link died mid-answer (never write to a dead link; the answer must still be heard).
    fn say(&mut self, pcm: Vec<u8>) {
        self.say_part(pcm, true, false);
    }

    /// `stamp` = this audio is Sora's reply, so the echo gate should cover it. The wake ack is not: it
    /// plays before the command, and stamping it would drop that command when there is no voiceprint.
    /// `ack` only labels the dev log line.
    fn say_part(&mut self, pcm: Vec<u8>, stamp: bool, ack: bool) {
        if stamp {
            self.last_spoken = Some(Instant::now());
        }
        let to_glasses = self.link.is_some() && !self.passive();
        // dev log: temporary until the speaker amp is fitted
        self.say_bytes += pcm.len();
        self.say_glasses = to_glasses;
        self.say_ack |= ack;
        if to_glasses {
            self.send(Request::Say(pcm));
            return;
        }
        if self.local_say.is_none() {
            self.local_say = crate::audio::Output::open().ok();
        }
        if let Some(o) = &self.local_say {
            o.write(&pcm);
        }
    }

    /// A whole clip (24 kHz mono PCM16) to the glasses, split so each frame stays small on the wire.
    fn say_clip(&mut self, pcm: &[u8]) {
        for part in pcm.chunks(SAY_CHUNK) {
            self.say_part(part.to_vec(), false, true);
        }
        self.say_end();
    }

    /// End of a clip: the board plays out its DMA tail; a local fallback keeps draining on its own thread.
    fn say_end(&mut self) {
        // dev log: temporary until the speaker amp is fitted
        if self.say_bytes > 0 {
            let audio_s = self.say_bytes as f32 / 48_000.0;
            let to = if self.say_glasses { "kacamata" } else { "laptop" };
            let line = if self.say_ack {
                format!("🔈 ack {audio_s:.1} s → {to}")
            } else {
                format!("🔈 jawaban {audio_s:.1} s ({} B) → {to}", self.say_bytes)
            };
            self.log(line);
            (self.say_bytes, self.say_ack, self.say_glasses) = (0, false, false);
        }
        if self.link.is_some() && !self.passive() {
            self.send(Request::SayEnd);
        }
    }

    fn ai_event(&mut self, e: Out) {
        let chat = |kind, text| ChatItem { kind, text, photo: None };
        match e {
            Out::Status(s) => {
                // what Sora is doing now, on the reply in the chat (a code the app translates)
                if s.starts_with("activity.") && self.chat_state.replying {
                    let r = self.chat_state.reply;
                    self.chat_ev("activity", r, &s, "");
                }
                self.ai_status = Some(s);
            }
            Out::Log(s) => self.log(s),
            Out::Heard(t) => {
                self.chat_user(&t);
                self.chat.push(chat(ChatKind::User, format!("🎤 {t}")));
            }
            Out::Tool(t) => {
                let tool = t.split_whitespace().next().unwrap_or_default();
                match tool {
                    "hutang" => self.chat_ev("changed", 0, "finance", ""),
                    "kalender" => self.chat_ev("changed", 0, "agenda", ""),
                    "daftar" => {
                        self.chat_ev("changed", 0, "todo", "");
                        self.chat_ev("changed", 0, "agenda", "");
                    }
                    _ => {}
                }
                self.chat.push(chat(ChatKind::Tool, t));
            }
            Out::Reply(t) => {
                self.chat_state.shown = t.clone();
                self.chat.push(chat(ChatKind::Bot, t));
            }
            Out::ReplyPart(t) => {
                if self.chat_state.replying {
                    let r = self.chat_state.reply;
                    self.chat_ev("part", r, &t, "");
                    self.chat_state.shown = t;
                }
            }
            Out::Saved(t) => self.chat_state.saved = t,
            Out::Title(t) => self.chat_ev("title", 0, &t, ""),
            Out::Session { id, turns } => {
                if self.chat_state.session != id || turns.is_some() {
                    let n = turns.as_deref().and_then(|t| serde_json::from_str::<serde_json::Value>(t).ok()).and_then(|v| v.as_array().map(Vec::len)).unwrap_or(0) as u32;
                    self.chat_state = ChatState { session: id, next: n, ..Default::default() };
                }
                if let Some(t) = turns {
                    self.chat_ev("session", 0, "", &t);
                }
            }
            Out::Error(e) => {
                self.chat_state.failed |= self.chat_state.replying;
                if let Some(line) = sora_core::net::blocked(&e) {
                    self.chat_state.blocked = Some(line);
                }
                // also to the log: the chat panel that showed these is gone from the UI
                self.log(format!("⚠ {e}"));
                self.chat.push(chat(ChatKind::Error, e));
            }
            Out::Photo(jpeg) => self.chat.push(ChatItem { kind: ChatKind::Photo, text: String::new(), photo: Some(Arc::new(jpeg)) }),
            Out::Done(next) => {
                self.ai_status = None;
                if std::mem::take(&mut self.chat_state.replying) {
                    let (r, t) = (self.chat_state.reply, self.chat_state.shown.clone());
                    if self.chat_state.failed {
                        let note = self.chat_state.blocked.take().unwrap_or_else(|| "error.chatFailed".into());
                        self.chat_ev("failed", r, &note, "");
                    } else if self.chat_state.stopped {
                        self.chat_ev("stopped", r, &t, "");
                    } else {
                        let saved = std::mem::take(&mut self.chat_state.saved);
                        self.chat_ev("done", r, &t, &saved);
                    }
                }
                if matches!(next, Next::Idle) {
                    self.end_voice(); // "makasih", or Sora closed the talk
                }
                let pending = self.pending.take();
                match next {
                    Next::Idle => {
                        self.listen = Listen::Idle;
                        self.wake_at = None;
                        // The queued utterance may itself be the wake word.
                        if let (Some((pcm, photo)), Ok(a)) = (pending, &self.ai) {
                            a.send(Job::Wake { pcm, mark: photo });
                            self.listen = Listen::Checking;
                        }
                    }
                    Next::Listen { chime } => {
                        self.wake(chime);
                        // Spoken right after the wake word, while it was still being checked: that's the command.
                        if let (Some((pcm, photo)), Ok(a)) = (pending, &self.ai) {
                            a.send(Job::Command { pcm, mark: photo });
                            self.resume = Some(self.listen);
                            self.listen = Listen::Busy;
                        }
                    }
                    Next::Rejected => self.listen = self.resume.take().unwrap_or(Listen::Idle),
                }
                self.flush_barge();
            }
            Out::Voice(t) => {
                // No voiceprint (first start, or forgotten): enrollment is mandatory and can't be skipped.
                if t.is_none() && self.enroll.is_none() {
                    self.start_enroll();
                }
                // recorded, or one from the account arrived while the first-start recording waited
                if t.is_some() {
                    self.enroll = None;
                }
                self.voice = t;
                self.send_voiceprint(); // enrolled, re-thresholded or forgotten: the glasses follow
            }
            Out::VoiceSaved => self.voice_saved += 1,
            Out::Barge { id, owner } => {
                if owner {
                    // The cut-in was the owner: its words are the next command, not a voiceprint retry
                    // (seen: rejected at 0.27 once the 8 s wake window had passed).
                    if let Ok(a) = &self.ai {
                        a.send(Job::TrustOwner);
                    }
                    // Cut early, mid-turn: the rest of that turn is the command (a finished turn's
                    // verdict is matched in `self.barge` below instead).
                    self.barge_cut = self.barge.as_ref().is_none_or(|b| b.0 != id);
                    self.log(format!(
                        "⏹ dipotong oleh suara pemilik (level {:.2}, kacamata {})",
                        assistant::speak_level(),
                        self.glasses_saying
                    ));
                }
                if let Some(b) = self.barge.as_mut().filter(|b| b.0 == id) {
                    b.3 = Some(owner);
                }
                self.flush_barge();
            }
            Out::NeedExtra { id, name, args } => {
                if self.link.is_some() {
                    self.send(Request::ExtraCall { id, name, args });
                } else if let Ok(a) = &self.ai {
                    let _ = a.extra.send((id, false, "kacamata tidak terhubung".into()));
                }
            }
            Out::NeedPhoto { mark, save } => {
                if self.link.is_some() {
                    self.send(Request::CamPhoto { id: mark, save });
                } else if let Ok(a) = &self.ai {
                    let _ = a.photo.send(Err("board tidak terhubung".into()));
                }
            }
            Out::Usage { usd, searches } => {
                self.usd += usd;
                self.searches += searches;
            }
            Out::Enrolled(n) => {
                if self.enroll.is_some() {
                    self.enroll = (n < assistant::ENROLL_TAKES).then_some(n);
                }
            }
            Out::Say(pcm) => {
                self.glasses_saying = true;
                self.say(pcm);
            }
            Out::SayEnd => {
                self.glasses_saying = false;
                self.say_end();
            }
        }
    }
}

pub fn out_dir() -> std::path::PathBuf {
    let d = crate::home().join("esp32-checker");
    let _ = std::fs::create_dir_all(&d);
    d
}

/// Two rising beeps, played when the wake word is recognised: 24 kHz mono PCM16 for the speaker.
fn chime() -> Vec<u8> {
    const RATE: usize = 24_000;
    let tone = |hz: f32, ms: usize| {
        let n = RATE * ms / 1000;
        (0..n).map(move |i| {
            let fade = (i.min(n - i) as f32 / 240.0).min(1.0);
            ((i as f32 * hz * std::f32::consts::TAU / RATE as f32).sin() * 9000.0 * fade) as i16
        })
    };
    tone(880.0, 90).chain(tone(1320.0, 120)).flat_map(i16::to_le_bytes).collect()
}

/// Follow-ups this quiet (SNR in multiples of the noise floor) are drowned by the room, so they need
/// the wake word again; clear speech still goes straight through.
fn needs_wake_word(snr: f32) -> bool {
    snr < 4.0
}

/// Within [`TRUST_AFTER_WAKE`] of the wake ack, the question that follows is taken as-is.
fn trusted_after_wake(wake_at: Option<Instant>, now: Instant) -> bool {
    wake_at.is_some_and(|t| now.duration_since(t) < TRUST_AFTER_WAKE)
}

/// Peak and RMS of i16 PCM: tells a silent stream from one RNNoise merely scores as noise.
fn levels(pcm: &[i16]) -> (u16, u32) {
    let peak = pcm.iter().map(|s| s.unsigned_abs()).max().unwrap_or(0);
    let rms = (pcm.iter().map(|&s| (s as f64) * (s as f64)).sum::<f64>() / pcm.len().max(1) as f64).sqrt() as u32;
    (peak, rms)
}

/// One value from the repo's .env (for app-side settings like PRESENCE_RSSI).
fn env_var(key: &str) -> Option<String> {
    std::fs::read_to_string(assistant::ENV_PATH)
        .ok()?
        .lines()
        .filter_map(|l| l.split_once('='))
        .find(|(k, _)| k.trim() == key)
        .map(|(_, v)| v.trim().to_string())
        .filter(|v| !v.is_empty())
}

pub fn fmt_uptime(ms: u64) -> String {
    let s = ms / 1000;
    format!("{}j {}m {}d", s / 3600, s / 60 % 60, s % 60)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn noisy_follow_up_needs_the_wake_word() {
        assert!(needs_wake_word(2.5));
        assert!(!needs_wake_word(7.0));
        assert!(!needs_wake_word(4.0));
    }

    #[test]
    fn the_question_right_after_the_wake_is_trusted() {
        let at = Instant::now();
        assert!(trusted_after_wake(Some(at), at));
        assert!(trusted_after_wake(Some(at), at + Duration::from_secs(7)));
        assert!(!trusted_after_wake(Some(at), at + Duration::from_secs(9)));
        assert!(!trusted_after_wake(None, at));
    }
}
