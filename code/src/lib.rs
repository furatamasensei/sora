//! Sora Code: the `sora` CLI and the OpenCode sidecar. The CLI is thin; the logic lives here so the
//! desktop panel (phase 2) reuses it.

pub mod api;
pub mod config;
pub mod login;
pub mod qr;
pub mod sidecar;

pub use api::{ApiError, models_lines, usage_line};
pub use config::{ModelInfo, engine_config};
pub use login::{Saved, load_saved, sign_in};
pub use sidecar::launch;
