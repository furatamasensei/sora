//! The computer side of Sora as one state machine, independent of any UI. Call [`Hub::poll`] often
//! (every ~20-50 ms, and whenever `notify` fires), send it commands, and draw [`Hub::view`].
use crate::assistant::{self, Job, Next, Out};
use crate::{speaker, Notify};
use sora_core::claim::clarity;
use sora_core::live::{LiveEvent, LiveTicket};
use sora_core::pcm::MIC_RATE;
use sora_core::vad::{Utterance, Vad};
use std::collections::VecDeque;
use std::sync::Arc;
use std::time::{Duration, Instant};

/// How long to keep listening for a command without the wake word: after the chime, and after a
/// reply (longer: the user may still be reading it).
const LISTEN_FOR: Duration = Duration::from_secs(8);
const FOLLOW_UP_FOR: Duration = Duration::from_secs(20);
/// A question this soon after the wake ack is trusted even when it sounds noisy: outdoors the laptop
/// mic is too far from the enrolled voiceprint, and asking for the wake word again loses the question.
const TRUST_AFTER_WAKE: Duration = Duration::from_secs(8);
/// Share of an utterance RNNoise must hear as a voice before it's transcribed (see `on_utterance`).
const MIN_VOICE_SHARE: f32 = 0.35;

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
    pub ai: AiView,
    pub chat: Vec<ChatItem>,
    pub mic: MicView,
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
}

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
    /// Voice mode runs through a Gemini Live session (`voice_live`); None = the pipeline below.
    live_voice: Option<crate::live_voice::LiveVoice>,
    /// What the user said this turn so far (Live sends it in pieces, before the reply).
    live_heard: String,
    chat_state: ChatState,
    chat_out: Vec<ChatEv>,
    notify: Notify,
    session_env: String,
    /// Voice assistant; Err = .env variables still missing, so it never starts.
    ai: Result<assistant::Assistant, Vec<String>>,
    chat: Vec<ChatItem>,
    ai_status: Option<String>,
    listen: Listen,
    /// One VAD for the laptop mic; `noise()` scores clarity for the LAN claim.
    vad: Vad,
    /// openWakeWord detector, when its models are installed (else the Whisper wake check only).
    kws: Option<crate::wake::WakeDetector>,
    /// One load attempt: a missing model must not be retried for every chunk.
    kws_failed: bool,
    /// The ack already played for the phrase the detector just heard: the next utterance is a command.
    kws_woke: bool,
    /// When the wake ack played: its question is trusted for [`TRUST_AFTER_WAKE`] (see `on_utterance`).
    wake_at: Option<Instant>,
    /// Silero segmentation: cuts utterances by speech probability, not by level (a steady hum
    /// kept the energy VAD above its floor forever). None = model missing: `vad` cuts them instead.
    seg: Option<crate::silero::Segmenter>,
    /// How long the owner pauses mid-sentence.
    seg_rhythm: std::sync::Arc<std::sync::Mutex<crate::silero::Rhythm>>,
    /// One load attempt: a missing model must not be retried for every chunk.
    seg_tried: bool,
    laptop_mic: Option<std::sync::mpsc::Receiver<Vec<i16>>>,
    /// Claims with the other brains on the LAN (the phone) so one "hey sora" is answered once.
    lan: Option<sora_core::claim::Lan>,
    /// Utterance waiting for rival claims: (audio, our score, speech end in Unix ms, claimed at).
    claim_wait: Option<(Vec<i16>, f32, i64, Instant)>,
    /// Noise cancelling for the meter/circle (level + RNNoise voice probability).
    nr: crate::denoise::Denoiser,
    /// Last 3 s of the always-on mic stream (meter + waveform).
    live: VecDeque<i16>,
    /// Utterance that finished while the previous one was still being wake-checked.
    pending: Option<Vec<i16>>,
    /// The wake chime, 24 kHz mono PCM16.
    chime: Vec<u8>,
    voice: Option<f32>,
    voice_saved: u32,
    /// Last moment the spoken reply was audible on the speaker.
    last_spoken: Option<Instant>,
    /// Some(takes recorded) while enrolling the owner's voice.
    enroll: Option<usize>,
    /// State to return to if a command turns out not to be the owner's voice.
    resume: Option<Listen>,
    /// Speech heard while busy, waiting for the barge-in verdict: (id, audio, stop?).
    barge: Option<(u64, Vec<i16>, Option<bool>)>,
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
}

impl Hub {
    pub fn new(notify: Notify) -> Self {
        let mut hub = Self {
            voice_mode: false,
            live_voice: None,
            live_heard: String::new(),
            chat_state: ChatState::default(),
            chat_out: vec![],
            devices: crate::devices::watch(notify.clone()),
            ai: assistant::load_config().map(|c| assistant::Assistant::spawn(c, notify.clone())),
            notify,
            session_env: String::new(),
            chat: vec![],
            ai_status: None,
            listen: Listen::Idle,
            vad: Default::default(),
            kws: None,
            kws_failed: false,
            kws_woke: false,
            wake_at: None,
            seg: None,
            seg_rhythm: Default::default(),
            seg_tried: false,
            laptop_mic: None,
            lan: None,
            claim_wait: None,
            nr: Default::default(),
            live: VecDeque::new(),
            pending: None,
            chime: chime(),
            voice: None,
            voice_saved: 0,
            last_spoken: None,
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
        hub
    }

    // ---------------- commands ----------------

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

    /// Voice mode through a Live session when `token` is set; any failure before `Ready` leaves the pipeline running.
    pub fn voice_live(&mut self, on: bool, token: String, model: String) {
        self.live_stop();
        self.voice(on);
        if let (true, false, Ok(a)) = (on, token.is_empty(), &self.ai) {
            self.live_voice = Some(crate::live_voice::LiveVoice::start(LiveTicket { token, model }, a.cfg.clone(), self.notify.clone()));
        }
    }

    /// Closes the Live session; the reply being written ends where it stands.
    fn live_stop(&mut self) {
        if self.live_voice.take().is_some() {
            self.live_finish(false);
            self.live_heard.clear();
            self.ai_status = None;
        }
    }

    /// Voice mode ends with the talk (silence, "makasih", Sora closing it).
    fn end_voice(&mut self) {
        self.live_stop();
        if std::mem::take(&mut self.voice_mode) {
            self.chat_ev("mode", 0, "text", "");
        }
    }

    /// A typed command.
    pub fn send_text(&mut self, text: String) {
        if text.trim().is_empty() || self.listen == Listen::Busy {
            return;
        }
        self.chat_user(&text);
        self.chat.push(ChatItem { kind: ChatKind::User, text: text.clone(), photo: None });
        if let Ok(a) = &self.ai {
            a.send(Job::Text { text });
            self.listen = Listen::Busy;
        }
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

    // ---------------- view ----------------

    pub fn view(&self) -> View {
        let recent = self.live.iter().rev().take(MIC_RATE as usize / 10);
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
                    wake,
                }
            }
        };
        View {
            devices: self.devices.lock().unwrap().clone(),
            ai,
            chat: self.chat.clone(),
            mic: MicView { speaking: self.speaking(), voice: self.nr.voice, rms, level: ((rms.max(1.0).log10() - 1.5) / 3.0).clamp(0.0, 1.0), wave },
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

    pub fn poll(&mut self) {
        self.poll_live();
        let mut ai_events = vec![];
        if let Ok(a) = &self.ai {
            while let Ok(e) = a.rx.try_recv() {
                ai_events.push(e);
            }
        }
        for e in ai_events {
            self.ai_event(e);
        }
        let laptop: Vec<Vec<i16>> = self.laptop_mic.as_ref().map(|m| m.try_iter().collect()).unwrap_or_default();
        for s in laptop.into_iter().filter(|s| !s.is_empty()) {
            self.on_audio(s);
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
        if let Some(l) = &self.lan {
            l.tick();
        }
        if self.claim_wait.as_ref().is_some_and(|w| w.3.elapsed() >= sora_core::claim::WINDOW) {
            let (pcm, score, end, at) = self.claim_wait.take().unwrap();
            if let Some(v) = self.lan.as_ref().map(|l| l.verdict(score, end)) {
                self.log(v);
            }
            if self.lan.as_ref().is_some_and(|l| l.beaten(score, end, at)) {
                self.log("🤝 perangkat lain lebih dekat ke pengguna, dia yang menjawab");
                self.listen = Listen::Idle;
                self.wake_at = None;
                self.pending = None; // what followed belongs to that conversation too
            } else {
                self.command(pcm);
            }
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

    fn poll_live(&mut self) {
        let Some(lv) = &mut self.live_voice else { return };
        let (events, tools) = lv.poll();
        for t in tools {
            self.tool_changed(&t);
        }
        for e in events {
            if self.live_voice.is_none() {
                break;
            }
            self.live_event(e);
        }
        // the talk stays open while the session runs: silence is the model's business
        if self.live_voice.as_ref().is_some_and(|l| l.ready) {
            self.listen = Listen::Awake(Instant::now() + LISTEN_FOR);
        }
    }

    fn live_event(&mut self, e: LiveEvent) {
        let Some(lv) = &mut self.live_voice else { return };
        match e {
            LiveEvent::Ready => {
                lv.ready = true;
                self.log("🎙 Gemini Live siap");
            }
            LiveEvent::Audio(pcm) => lv.play(&pcm),
            LiveEvent::Interrupted => {
                lv.cut();
                self.live_finish(false);
                self.ai_status = None;
            }
            LiveEvent::Heard(t) => self.live_heard.push_str(&t),
            LiveEvent::Said(t) => {
                self.live_turn();
                self.chat_state.shown.push_str(&t);
                let (r, shown) = (self.chat_state.reply, self.chat_state.shown.clone());
                self.chat_ev("part", r, &shown, "");
            }
            LiveEvent::ToolCall { id, name, args } => {
                lv.tool(id, name.clone(), args);
                self.live_turn();
                let (r, code) = (self.chat_state.reply, sora_core::agent::activity(&name));
                self.chat_ev("activity", r, code, "");
                self.ai_status = Some(code.into());
                self.chat.push(ChatItem { kind: ChatKind::Tool, text: name, photo: None });
            }
            LiveEvent::TurnDone => {
                if !self.live_heard.trim().is_empty() {
                    self.live_turn();
                }
                self.live_finish(true);
                self.ai_status = None;
            }
            LiveEvent::Closed(reason) => {
                let ready = lv.ready;
                self.live_stop();
                self.log(format!("Gemini Live berhenti{}: {}", if ready { "" } else { " sebelum siap, pipeline lama dipakai" }, reason.as_deref().unwrap_or("ditutup")));
                if ready {
                    self.end_voice();
                } else if self.listen != Listen::Busy {
                    (self.wake_at, self.listen) = (Some(Instant::now()), Listen::Awake(Instant::now() + LISTEN_FOR));
                }
            }
        }
    }

    /// The chat shows the user's words and Sora starting to reply, once per turn, at the model's first output.
    fn live_turn(&mut self) {
        if self.chat_state.replying {
            return;
        }
        let heard = std::mem::take(&mut self.live_heard);
        let heard = heard.trim();
        if heard.is_empty() {
            let c = &mut self.chat_state;
            let r = c.next;
            (c.next, c.reply, c.replying, c.stopped, c.failed) = (r + 1, r, true, false, false);
            c.shown.clear();
            self.chat_ev("start", r, "", "");
        } else {
            self.chat_user(heard);
            self.chat.push(ChatItem { kind: ChatKind::User, text: format!("🎤 {heard}"), photo: None });
        }
    }

    /// Ends the reply on screen: finished (`done`) or cut off (`stopped`).
    fn live_finish(&mut self, done: bool) {
        if !std::mem::take(&mut self.chat_state.replying) {
            return;
        }
        let (r, t) = (self.chat_state.reply, std::mem::take(&mut self.chat_state.shown));
        if !t.is_empty() {
            self.chat.push(ChatItem { kind: ChatKind::Bot, text: t.clone(), photo: None });
        }
        self.chat_ev(if done { "done" } else { "stopped" }, r, &t, if done { t.as_str() } else { "" });
    }

    /// A tool changed data the app shows: the pages reload it.
    fn tool_changed(&mut self, tool: &str) {
        match tool {
            "hutang" => self.chat_ev("changed", 0, "finance", ""),
            "kalender" => self.chat_ev("changed", 0, "agenda", ""),
            "daftar" => {
                self.chat_ev("changed", 0, "todo", "");
                self.chat_ev("changed", 0, "agenda", "");
            }
            _ => {}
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

    /// The woken utterance goes to the worker as a command; the conversation stays open after it.
    fn command(&mut self, pcm: Vec<i16>) {
        if let Ok(a) = &self.ai {
            a.send(Job::Command { pcm });
            self.resume = Some(Listen::Awake(Instant::now() + FOLLOW_UP_FOR));
            self.listen = Listen::Busy;
        }
    }

    fn speaking(&self) -> bool {
        self.vad.speaking()
    }

    /// The reply is coming out of the speaker right now, so cutting it off discards something heard.
    fn reply_audible(&self) -> bool {
        assistant::speak_level() > 0.0
    }

    /// While the reply plays on speakers, a plain mic hears Sora itself and the voiceprint is the only
    /// separator (any-speech trust made Sora cut itself). The laptop mic is echo-cancelled in the app
    /// (`sora_core::aec`, Silero > 0.5 on 0–1% of the reply's echo), so there any speech is the user.
    /// Not before the canceller has heard ~3 s of the speaker (`aec::warmed`): until then the voiceprint decides.
    fn trusted(&self) -> bool {
        sora_core::aec::warmed()
    }

    /// Mic audio from the laptop.
    fn on_audio(&mut self, s: Vec<i16>) {
        if assistant::speak_level() > 0.0 {
            self.last_spoken = Some(Instant::now());
        }
        // Denoised audio feeds only the meter: RNNoise also dims this mic's voice, which kept the
        // VAD (and so the wake word) from ever triggering. Whisper copes with the raw noise.
        self.live.extend(self.nr.push(&s));
        while self.live.len() > MIC_RATE as usize * 3 {
            self.live.pop_front();
        }
        // Live hears the mic itself: no wake word, VAD or transcription here
        if let Some(lv) = &self.live_voice {
            lv.send_audio(&s);
            return;
        }
        if self.ai.is_err() {
            return;
        }
        // Wake word on the raw stream: the ack plays now, not after the utterance's tail and Whisper.
        if self.kws.is_none() && !self.kws_failed {
            match crate::wake::WakeDetector::load() {
                Ok(k) => {
                    self.kws = Some(k);
                    self.log("👂 wake ONNX aktif (mic laptop)");
                }
                Err(e) => {
                    self.kws_failed = true;
                    self.log(format!("👂 wake ONNX gagal (mic laptop): {e}; bangun lewat suara mati"));
                }
            }
        }
        let hit = self.kws.as_mut().is_some_and(|k| k.push(&s));
        if hit && self.listen != Listen::Busy {
            let score = self.kws.as_ref().map_or(0.0, |k| k.score());
            self.log(format!("👂 wake ONNX: {score:.2}"));
            // No trust here: the detector hears anyone say it, so the command still gets the voiceprint check.
            self.kws_woke = true;
            self.wake(true);
        }
        let was = self.speaking();
        // Silero cuts the utterance (a level gate never closes over steady noise); the energy VAD
        // still feeds `noise()`/clarity. No model: its cut is the only one.
        if self.seg.is_none() && !self.seg_tried {
            self.seg_tried = true;
            match crate::silero::Silero::load() {
                Ok(v) => {
                    self.seg = Some(crate::silero::Segmenter::sharing(v, std::sync::Arc::clone(&self.seg_rhythm)));
                    self.log("👂 Silero segmenter aktif (mic laptop)");
                }
                Err(e) => self.log(format!("👂 Silero gagal (mic laptop): {e}")),
            }
        }
        let energy = self.vad.push(&s);
        let done = match &mut self.seg {
            Some(g) => g.push(&s),
            None => energy,
        };
        if !was && (self.speaking() || !done.is_empty()) {
            assistant::NEW_UTTERANCE.store(true, std::sync::atomic::Ordering::SeqCst);
        }
        // Barge-in: 1.5 s into speech while it's answering, ask whose voice it is, so a "stop / bukan
        // itu…" cuts the reply off without waiting for the sentence to end.
        // Trusted (echo-cancelled): Silero's open turn decides, 0.6 s in (pre-roll included), no voiceprint.
        let trusted = self.trusted();
        let seg = self.seg.as_ref().filter(|_| trusted);
        let speaking = seg.map_or_else(|| self.speaking(), |g| g.speaking());
        let (heard, need) = match seg {
            Some(g) => (g.current().len(), MIC_RATE as usize * 6 / 10),
            None => (self.vad.current().len(), speaker::PART),
        };
        if !speaking {
            self.barge_early = false;
        } else if self.listen == Listen::Busy && self.reply_audible() && !self.barge_early && heard >= need {
            self.barge_early = true;
            self.barge_id += 1;
            let pcm = match self.seg.as_ref().filter(|_| trusted) {
                Some(g) => g.current().to_vec(),
                None => self.vad.current().to_vec(),
            };
            if let Ok(a) = &self.ai {
                a.check_barge(self.barge_id, pcm, trusted);
            }
            if let Some(g) = self.seg.as_mut().filter(|_| trusted) {
                g.hold();
            }
        }
        for u in done {
            self.on_utterance(u);
        }
    }

    fn on_utterance(&mut self, u: Utterance) {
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
        let detik = u.pcm.len() as f32 / MIC_RATE as f32;
        if let Some(v) = &mut self.seg {
            let prob = v.prob(&u.pcm);
            if prob < 0.5 {
                let (peak, rms) = levels(&u.pcm);
                self.log(format!(
                    "🔇 diabaikan: bukan suara orang (VAD {prob:.2}, {detik:.1} s, peak {peak}, rms {rms})"
                ));
                return;
            }
        } else {
            let share = crate::denoise::voice_share(&u.pcm);
            if share < MIN_VOICE_SHARE {
                let (peak, rms) = levels(&u.pcm);
                self.log(format!(
                    "🔇 diabaikan: bukan suara orang ({:.0}% suara, {detik:.1} s, peak {peak}, rms {rms})",
                    share * 100.0
                ));
                return;
            }
        }
        self.log("🎙 didengar lewat mic laptop");
        if let (Some(_), Ok(a)) = (self.enroll, &self.ai) {
            a.send(Job::Enroll(u.pcm));
            return;
        }
        // How close this utterance's audio got to the wake threshold.
        if let Some(max) = self.kws.as_mut().map(|k| k.take_max()) {
            self.log(format!("👂 skor wake maks {max:.2}"));
        }
        // The words that cut the reply off: the owner is already proven, so no noise or voiceprint gate;
        // sent once the cancelled job has wound down (`flush_barge`).
        if std::mem::take(&mut self.barge_cut) {
            self.barge = Some((0, u.pcm, Some(true)));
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
                let (score, end) = (clarity(&u.pcm, self.vad.noise()), sora_core::claim::ended_ms(u.tail_secs));
                if self.lan.as_ref().is_some_and(|l| l.claim(score, end)) {
                    self.listen = Listen::Checking;
                    self.claim_wait = Some((u.pcm, score, end, Instant::now()));
                } else {
                    self.command(u.pcm);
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
            Listen::Checking => self.pending = Some(u.pcm),
            Listen::Awake(_) => {
                // A noisy follow-up (another voice, TV) must say the wake word again: the voiceprint
                // false-accepts there (0.64 seen), and the window is long enough to catch it all.
                let score = clarity(&u.pcm, self.vad.noise());
                let acked = std::mem::take(&mut self.kws_woke); // the detector already heard it
                if !acked && needs_wake_word(score) && !trusted_after_wake(self.wake_at, Instant::now()) {
                    noisy = Some(score);
                    a.send(Job::Wake { pcm: u.pcm });
                } else {
                    a.send(Job::Command { pcm: u.pcm });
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
                a.check_barge(self.barge_id, u.pcm.clone(), self.trusted());
                self.barge = Some((self.barge_id, u.pcm, None));
            }
        }
        if let Some(score) = noisy {
            self.log(format!("🌀 berisik (snr {score:.1}x): wake word wajib"));
        }
    }

    /// Sends the interrupting utterance as a command once its owner verdict is in and the cancelled
    /// job has finished (the two arrive in either order).
    fn flush_barge(&mut self) {
        match self.barge.as_ref().map(|b| b.2) {
            Some(Some(false)) => self.barge = None,
            Some(Some(true)) if self.listen != Listen::Busy => {
                let (_, pcm, _) = self.barge.take().unwrap();
                if let Ok(a) = &self.ai {
                    a.send(Job::Command { pcm });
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
            assistant::play_clip(ack.and_then(|p| std::fs::read(p).ok()).unwrap_or_else(|| self.chime.clone()));
            self.wake_at = Some(Instant::now());
        }
        self.listen = Listen::Awake(Instant::now() + if chime { LISTEN_FOR } else { FOLLOW_UP_FOR });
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
                self.tool_changed(tool);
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
                        if let (Some(pcm), Ok(a)) = (pending, &self.ai) {
                            a.send(Job::Wake { pcm });
                            self.listen = Listen::Checking;
                        }
                    }
                    Next::Listen { chime } => {
                        self.wake(chime);
                        // Spoken right after the wake word, while it was still being checked: that's the command.
                        if let (Some(pcm), Ok(a)) = (pending, &self.ai) {
                            a.send(Job::Command { pcm });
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
                    self.log(format!("⏹ dipotong oleh suara pemilik (level {:.2})", assistant::speak_level()));
                }
                if let Some(b) = self.barge.as_mut().filter(|b| b.0 == id) {
                    b.2 = Some(owner);
                }
                self.flush_barge();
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
