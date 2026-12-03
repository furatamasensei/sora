//! Messages between the Flutter UI and the Rust hub (Dart classes come from `rinf gen`).
//! The hub turns its state into display-ready text, so the Dart side only draws.
use rinf::{DartSignal, DartSignalBinary, RustSignal, RustSignalBinary, SignalPiece};
use serde::{Deserialize, Serialize};

/// Everything the user can do in the desktop UI.
#[derive(Deserialize, DartSignal)]
pub enum UiCommand {
    Connect { port: String },
    Disconnect,
    ResetBoard,
    RefreshPorts,
    ClearNotice,
    SendText { text: String },
    Typing,
    ResetChat,
    SetSpeak { on: bool },
    StartEnroll,
    ForgetVoice,
    SetThreshold { value: f32 },
    /// The owner's voiceprint from the account (`Voiceprint::to_json`): used instead of recording it here.
    SetVoiceprint { json: String },
    Look { secs: u32 },
    ReloadEnv,
    WifiScan,
    WifiConnect { ssid: String, password: String },
    WifiDisconnect,
    BleScan,
    BleAdvertise { on: bool },
    /// Signed in: the session token as every provider's key (`sessionEnv` lines).
    Session { keys: String },
    /// Take the offered input instead of the default mic that hears nothing.
    UseMic { name: String },
    /// Keep the silent default mic (muted on purpose): stop offering.
    KeepMic,
    /// Chat: continue the stored conversation `id` (its turns become Sora's memory).
    OpenSession { id: String },
    /// Chat: voice mode on (listen now, replies spoken) or off (text mode, the mic closed).
    Voice { on: bool },
    /// Chat: read this reply aloud once.
    Speak { text: String },
    /// Chat: stop the reply being written, or the reading aloud.
    Stop,
}

/// The chat page's events, phone and desktop alike (contract: specs/003-chat-composer/contracts/chat-signals.md).
/// Per exchange: `user` → `start` → (`activity` | `part`)* → `done` | `stopped` | `failed`; `session` when a conversation
/// is opened or started (`turns` = its messages as JSON); `mode` = `text` | `voice`. On `done`, `turns` carries the
/// reply's stored form (secrets as `[rahasia]`): the only text the user's feedback may send.
#[derive(Serialize, RustSignal)]
pub struct ChatEvent {
    pub kind: String,
    pub session: String,
    pub id: u32,
    pub text: String,
    pub turns: String,
}

/// Snapshot of the whole UI, sent ~10×/s.
#[derive(Serialize, RustSignal)]
pub struct UiView {
    /// This computer's own microphones, speakers and cameras (enumerated, empty = none).
    pub mics: Vec<String>,
    pub speakers: Vec<String>,
    pub cameras: Vec<String>,
    /// Pairing progress from the glasses; a new `pair_seq` = a new message (same text may repeat).
    pub pair_seq: u32,
    pub pair_state: String,
    pub pair_text: String,
    pub ports: Vec<String>,
    pub port: String,
    pub connected: bool,
    /// "off" (grey), "wait" (amber), "ok" (green) — for the status dot.
    pub link_state: String,
    pub link_text: String,
    /// Phone companion linked to the glasses (as last reported by them).
    pub phone_linked: bool,
    pub presence_state: String,
    pub presence_text: String,
    /// Bluetooth signal of the glasses in dBm, when near.
    pub presence_rssi: Option<f32>,
    pub presence_hint: String,
    pub info_text: String,
    pub info_hint: String,
    pub corrupt: u32,
    /// .env variables still missing; non-empty = assistant off.
    pub ai_missing: Vec<String>,
    pub env_path: String,
    /// "idle" / "checking" / "awake" / "busy".
    pub listen: String,
    pub listen_text: String,
    pub wake: String,
    pub providers: String,
    pub cost_text: String,
    pub standalone: String,
    pub has_tts: bool,
    pub speak: bool,
    /// Owner voiceprint threshold, or negative = not enrolled (answers anyone).
    pub voice: f32,
    /// 0 = not enrolling, else the step (1-based) of `enroll_total`, saying `enroll_line`.
    pub enroll_step: u32,
    pub enroll_total: u32,
    pub enroll_line: String,
    pub chat: Vec<ChatPiece>,
    pub cam_awake: bool,
    pub mic_speaking: bool,
    pub mic_level: f32,
    pub mic_voice: f32,
    pub mic_rms: f32,
    pub wave: Vec<f32>,
    pub aps: Vec<ApPiece>,
    pub wifi_scanning: bool,
    pub wifi_text: String,
    pub ble: Vec<BlePiece>,
    pub ble_scanning: bool,
    pub ble_adv: bool,
    pub log: Vec<String>,
    pub notice: String,
    /// What speech-to-text heard last.
    pub heard: String,
    /// Which utterance `heard` belongs to (a new one animates in).
    pub heard_id: u32,
    /// Loudness (0..1) of the spoken reply playing now.
    pub speak_level: f32,
    /// What Sora is doing right now ("activity.web_search", a code), empty when idle.
    pub activity: String,
    /// Sora's latest reply.
    pub reply: String,
    /// The mic Sora listens on hears nothing at all ('' = fine), and an input that does hear the room.
    pub mic_dead: String,
    pub mic_offer: String,
}

#[derive(Serialize, SignalPiece)]
pub struct ChatPiece {
    /// "user" / "tool" / "photo" / "bot" / "error".
    pub kind: String,
    pub text: String,
    /// For photos: the id its JPEG arrives under in a `PhotoBlob`.
    pub photo: u32,
}

#[derive(Serialize, SignalPiece)]
pub struct ApPiece {
    pub ssid: String,
    pub rssi: i32,
    pub channel: u32,
    pub auth: String,
    pub bssid: String,
}

#[derive(Serialize, SignalPiece)]
pub struct BlePiece {
    pub addr: String,
    pub name: String,
    pub rssi: i32,
}

/// A photo shown in the chat; the JPEG is the binary part.
#[derive(Serialize, RustSignalBinary)]
pub struct PhotoBlob {
    pub id: u32,
}

/// Unpaired glasses' camera view (aiming at the pairing QR); the binary is `w`x`h` 8-bit gray.
#[derive(Serialize, RustSignalBinary)]
pub struct ScanBlob {
    pub w: u32,
    pub h: u32,
}

// ---------------- phone: Sora's own ear and brain (Android, native/hub/src/phone.rs) ----------------

/// Everything the phone UI can ask of Sora on the phone (mirrors the desktop's `UiCommand`).
#[cfg_attr(not(target_os = "android"), allow(dead_code))]
#[derive(Deserialize, DartSignal)]
pub enum PhoneCommand {
    /// Start Sora: `env` = the session's provider keys (`<P>_API_KEY=<token>` lines), the phone's tools (JSON array).
    Start { env: String, tools: String },
    /// Signed in again after the session ran out: the new token for every provider call.
    Session { token: String },
    /// The phone listens only while it is the nearest brain (not linked to the glasses).
    Ear { on: bool },
    /// The app is on screen (resumed); the mic closes while it isn't.
    Front { on: bool },
    ToolResult { id: u32, ok: bool, text: String },
    StartEnroll,
    ForgetVoice,
    SetThreshold { value: f32 },
    /// The owner's voiceprint from the account (`Voiceprint::to_json`): used instead of recording it here.
    SetVoiceprint { json: String },
    SetSpeak { on: bool },
    /// The glasses ask whether an utterance is the owner's: quantized features (base64) + voiceprint.
    VerifyGlasses { id: u32, frames: u32, feats: String, voiceprint: String },
    /// The phone's assistant card (system gesture) opened or closed: while open the mic is on and Sora listens at once.
    Assist { on: bool },
    /// Typed in the assistant card or the chat: answered in text only, never spoken.
    Type { text: String },
    /// Chat: a new empty conversation (Sora forgets the current one).
    NewSession,
    /// Chat: continue the stored conversation `id`.
    OpenSession { id: String },
    /// Chat: voice mode on (listen now, replies spoken) or off (text mode, the mic closed).
    Voice { on: bool },
    /// Chat: read this reply aloud once.
    Speak { text: String },
    /// Chat: stop the reply being written, or the reading aloud.
    Stop,
}

/// A chat message with an attachment (phone and desktop): the binary is the file (a photo is seen with the message,
/// a file is read on request by the attachment reader); `name` empty = no attachment.
#[derive(Deserialize, DartSignalBinary)]
pub struct ChatSend {
    pub text: String,
    pub name: String,
    pub mime: String,
}

/// What was on screen when the assistant card opened: its visible text and the app's web link; the binary is a JPEG
/// screenshot (empty when the screen is protected or screenshot access is off). Kept only while the card is open.
#[cfg_attr(not(target_os = "android"), allow(dead_code))]
#[derive(Deserialize, DartSignalBinary)]
pub struct AssistScreen {
    pub text: String,
    pub url: String,
}

/// An onboarding line in Sora's voice: the binary is 24 kHz mono PCM16 (an app asset); empty = stop.
/// Played by the phone's speaker on Android, by the computer's on desktop.
#[derive(Deserialize, DartSignalBinary)]
pub struct PhonePlay {}

/// Snapshot of Sora on the phone, ~10×/s (the same fields the desktop's `UiView` has for its home page).
#[cfg_attr(not(target_os = "android"), allow(dead_code))]
#[derive(Serialize, RustSignal)]
pub struct PhoneView {
    /// .env variables still missing; non-empty = assistant off.
    pub ai_missing: Vec<String>,
    /// "idle" / "awake" / "busy".
    pub listen: String,
    pub wake: String,
    pub providers: String,
    pub has_tts: bool,
    pub speak: bool,
    /// Owner voiceprint threshold, or negative = not enrolled.
    pub voice: f32,
    pub enroll_step: u32,
    pub enroll_total: u32,
    pub enroll_line: String,
    /// The last voice-setup take didn't count: "", "mismatch" (another line was heard) or "failed" (not
    /// transcribed: network, server, session).
    pub enroll_error: String,
    /// Listening on the phone's own mic (not linked to the glasses, or recording the voice).
    pub ear: bool,
    pub mic_speaking: bool,
    pub mic_level: f32,
    pub heard: String,
    pub heard_id: u32,
    pub speak_level: f32,
    pub activity: String,
    pub reply: String,
    pub log: Vec<String>,
    /// Other brains heard on the LAN lately ("laptop", "kacamata").
    pub lan_peers: Vec<String>,
    /// The server refused the session (expired or revoked): sign in again.
    pub signed_out: bool,
}

/// Sora wants a phone tool run (messages, calls…); answer with `PhoneCommand::ToolResult`.
#[cfg_attr(not(target_os = "android"), allow(dead_code))]
#[derive(Serialize, RustSignal)]
pub struct PhoneToolCall {
    pub id: u32,
    pub name: String,
    pub args: String,
}

/// Answer to `VerifyGlasses`: ok + similarity as text, or the error.
#[cfg_attr(not(target_os = "android"), allow(dead_code))]
#[derive(Serialize, RustSignal)]
pub struct PhoneVerdict {
    pub id: u32,
    pub ok: bool,
    pub text: String,
}

/// The owner's voiceprint was saved on this device (recorded or re-thresholded; `Voiceprint::to_json`, empty =
/// forgotten): the app keeps the account's copy in step. Not sent for one that came from the account.
#[derive(Serialize, RustSignal)]
pub struct VoiceprintSaved {
    pub json: String,
}
