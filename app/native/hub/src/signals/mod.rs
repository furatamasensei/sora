//! Messages between the Flutter UI and the Rust hub (Dart classes come from `rinf gen`).
//! The hub turns its state into display-ready text, so the Dart side only draws.
use rinf::{DartSignal, RustSignal, RustSignalBinary, SignalPiece};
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
    Look { secs: u32 },
    SendConfig,
    ReloadEnv,
    WifiScan,
    WifiConnect { ssid: String, password: String },
    WifiDisconnect,
    BleScan,
    BleAdvertise { on: bool },
}

/// Snapshot of the whole UI, sent ~10×/s.
#[derive(Serialize, RustSignal)]
pub struct UiView {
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
    /// What Sora is doing right now ("Mencari di web…"), empty when idle.
    pub activity: String,
    /// Sora's latest reply.
    pub reply: String,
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
