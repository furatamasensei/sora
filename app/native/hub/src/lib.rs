//! Rust side of the Yui app (Rinf). On computers it runs the hub — the link to the glasses,
//! presence, voice and assistant — and streams a UI snapshot to Flutter. On Android it is empty:
//! the phone companion is pure Dart.
mod signals;
#[cfg(not(target_os = "android"))]
mod desktop;

use rinf::{dart_shutdown, write_interface};

write_interface!();

#[tokio::main(flavor = "current_thread")]
async fn main() {
    #[cfg(not(target_os = "android"))]
    desktop::start();
    dart_shutdown().await;
}
