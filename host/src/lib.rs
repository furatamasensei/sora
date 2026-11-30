//! Sora on a computer, without any UI: the link to the glasses (USB or WiFi), Bluetooth presence, the
//! always-on voice pipeline (VAD, wake word, owner voice, barge-in), the camera handling and the
//! assistant (sora-core). A UI (Flutter via Rinf, or the old egui app) sends commands to [`hub::Hub`] and
//! renders its [`hub::View`].
pub mod assistant;
pub mod audio;
pub mod browser;
pub mod denoise;
pub mod devices;
pub mod ears;
pub mod hub;
pub mod link;
pub mod mic;
pub mod presence;
pub mod screen;
pub mod silero;
pub mod speaker;
pub mod wake;
pub mod webcam;

/// The user's home ($HOME; %USERPROFILE% on Windows, where HOME is unset outside a Unix shell).
pub fn home() -> std::path::PathBuf {
    std::env::home_dir().unwrap_or_else(|| ".".into())
}

/// Called from background threads when something new is ready (the UI then polls the hub).
pub type Notify = std::sync::Arc<dyn Fn() + Send + Sync>;

/// ONNX Runtime allows exactly one environment per process, and every session must be built from it.
pub fn ort_env() -> Result<&'static ort::environment::Environment, String> {
    static ENV: std::sync::OnceLock<ort::environment::Environment> = std::sync::OnceLock::new();
    static HANDSHAKE: std::sync::Mutex<()> = std::sync::Mutex::new(());
    if let Some(env) = ENV.get() {
        return Ok(env);
    }
    let _lock = HANDSHAKE.lock().map_err(|_| "kunci ort rusak".to_string())?;
    if let Some(env) = ENV.get() {
        return Ok(env);
    }
    let env = ort::init().build().map_err(|e| e.to_string())?;
    ENV.set(env).map_err(|_| "env ort sudah ada".to_string())?;
    ENV.get().ok_or_else(|| "env ort hilang".to_string())
}
pub use protocol;
