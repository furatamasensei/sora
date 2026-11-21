//! The long-running parts of the app. Each owns its state on its own thread(s) and is driven by messages: Dart
//! signals in, snapshots and tool calls out (`crate::signals`), channels between threads.
#[cfg(any(target_os = "android", test))]
mod barge;
#[cfg(not(target_os = "android"))]
mod desktop;
#[cfg(target_os = "android")]
mod phone;

/// Starts this platform's actors: the hub on a computer, Sora's ear and brain on a phone.
pub fn create_actors() {
    #[cfg(not(target_os = "android"))]
    desktop::start();
    #[cfg(target_os = "android")]
    phone::start();
}
