//! What this computer has: microphones, speakers and cameras, enumerated (never assumed) so every feature can
//! check before it needs one. Thousands of different laptops run this; none of them is special here.
use std::sync::{Arc, Mutex};
use std::time::Duration;

#[derive(Default, Clone, Debug, PartialEq)]
pub struct Devices {
    pub mics: Vec<String>,
    pub speakers: Vec<String>,
    pub cameras: Vec<String>,
}

/// One look at the hardware now. A backend that fails (no sound server, no video driver) counts as "none".
pub fn probe() -> Devices {
    // cameras are not polled: nothing needs them listed; `camera_names` looks them up when Sora wants a photo
    Devices { mics: audio_names(true), speakers: audio_names(false), cameras: vec![] }
}

/// The system's default input/output, as the OS chose it. Listing every device instead opened each ALSA PCM in
/// turn every probe (slow, error spam, and it could grab a device in use); the default is what Sora uses anyway.
fn audio_names(input: bool) -> Vec<String> {
    use cpal::traits::{DeviceTrait, HostTrait};
    let host = cpal::default_host();
    let dev = if input { host.default_input_device() } else { host.default_output_device() };
    // a default with no usable format is a placeholder (a sound server with nothing behind it), not a device
    let usable = |d: &cpal::Device| if input { d.default_input_config().is_ok() } else { d.default_output_config().is_ok() };
    dev.filter(usable).and_then(|d| d.name().ok()).into_iter().collect()
}

pub fn camera_names() -> Vec<String> {
    let mut names: Vec<String> = nokhwa::query(nokhwa::utils::ApiBackend::Auto).map(|c| c.iter().map(|i| i.human_name()).collect()).unwrap_or_default();
    names.dedup(); // one webcam can show up as two video nodes (measured: the same name twice)
    names
}

/// Probes every 5 s on its own thread (enumeration can take ~100 ms); `notify` when something was plugged or
/// unplugged. The thread ends once the returned handle is dropped (a hot restart builds a new hub).
pub fn watch(notify: crate::Notify) -> Arc<Mutex<Devices>> {
    let out = Arc::new(Mutex::new(probe()));
    let weak = Arc::downgrade(&out);
    std::thread::spawn(move || loop {
        std::thread::sleep(Duration::from_secs(5));
        let Some(seen) = weak.upgrade() else { return };
        let now = probe();
        let mut g = seen.lock().unwrap();
        if *g != now {
            *g = now;
            drop(g);
            notify();
        }
    });
    out
}

#[cfg(test)]
mod tests {
    #[test]
    fn probe_does_not_panic() {
        let d = super::probe(); // whatever this machine has, maybe nothing
        assert!(d.mics.iter().chain(&d.speakers).chain(&d.cameras).all(|n| !n.is_empty()));
    }
}
