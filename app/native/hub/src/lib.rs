//! Rust side of the Yui app (Rinf). On computers it runs the hub — the link to the glasses,
//! presence, voice and assistant — and streams a UI snapshot to Flutter. On Android it is Sora's own
//! ear and brain for when the phone is away from the glasses (the BLE companion itself is Dart).
mod signals;
#[cfg(not(target_os = "android"))]
mod desktop;
#[cfg(any(target_os = "android", test))]
mod barge;
#[cfg(target_os = "android")]
mod phone;

use rinf::{dart_shutdown, write_interface};

write_interface!();

#[tokio::main(flavor = "current_thread")]
async fn main() {
    #[cfg(not(target_os = "android"))]
    desktop::start();
    #[cfg(target_os = "android")]
    phone::start();
    dart_shutdown().await;
}
