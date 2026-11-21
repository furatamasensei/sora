//! Rust side of the Sora app (Rinf: Rust owns the business logic, Flutter draws it). On computers it runs the hub —
//! the link to the glasses, presence, voice and assistant — and streams a UI snapshot to Flutter. On Android it is
//! Sora's own ear and brain for when the phone is away from the glasses (the BLE companion itself is Dart).
//!
//! Layout as Rinf recommends: `signals` holds every message crossing to and from Dart, `actors` the long-running
//! parts that own their state and talk through messages.
mod actors;
mod signals;

use rinf::{dart_shutdown, write_interface};

write_interface!();

#[tokio::main(flavor = "current_thread")]
async fn main() {
    actors::create_actors();
    dart_shutdown().await;
}
