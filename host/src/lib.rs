//! Yui on a computer, without any UI: the link to the glasses (USB or WiFi), Bluetooth presence, the
//! always-on voice pipeline (VAD, wake word, owner voice, barge-in), the camera handling and the
//! assistant (yui-core). A UI (Flutter via Rinf, or the old egui app) sends commands to [`hub::Hub`] and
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
pub mod speaker;
pub mod webcam;

/// Called from background threads when something new is ready (the UI then polls the hub).
pub type Notify = std::sync::Arc<dyn Fn() + Send + Sync>;
pub use protocol;
