//! The laptop's own mic as a second ear, 16 kHz mono PCM in 100 ms chunks (any OS and device: see audio.rs).
//!
//! Sora follows the system's default mic. A default that hears nothing at all (an empty jack Windows still lists as
//! active: raw peak ~0.0005, measured, against ~0.024 for a laptop's mic array in a quiet room) is never swapped
//! silently: it may be muted on purpose. The app offers the input that does hear the room, and remembers the answer.
use std::sync::atomic::AtomicU32;
use std::sync::mpsc::Receiver;
use std::sync::Arc;

/// Raw peak over 5 s below this: the input is dead (digital silence), not a quiet room.
pub const DEAD: f32 = 0.002;
/// Raw peak an input needs to be offered instead of a dead one.
pub const LIVE: f32 = 0.005;

/// Opens `name` when that input exists, else the default; errs when the computer has none. Gives the chunks, a
/// description, the device's name and its raw peak since last read (f32 bits). An empty chunk now and then is the
/// stream's keep-alive probe, not audio.
pub fn spawn(notify: crate::Notify, name: Option<String>) -> Result<(Receiver<Vec<i16>>, String, String, Arc<AtomicU32>), String> {
    crate::audio::mic(sora_core::pcm::MIC_RATE as usize / 10, notify, name)
}

/// What the user answered about a dead default mic, kept in ~/esp32-checker/mic: use `instead` while the system's
/// default is `when` (another default, e.g. a headset picked later, is followed again), or leave the `ignore`d ones
/// alone (muted on purpose).
#[derive(Default, Debug, PartialEq)]
pub struct Pref {
    pub when: String,
    pub instead: String,
    pub ignore: Vec<String>,
}

impl Pref {
    fn path() -> std::path::PathBuf {
        crate::hub::out_dir().join("mic")
    }

    pub fn load() -> Self {
        Self::parse(&std::fs::read_to_string(Self::path()).unwrap_or_default())
    }

    pub fn save(&self) {
        let _ = std::fs::write(Self::path(), self.render());
    }

    fn parse(s: &str) -> Self {
        let mut p = Self::default();
        for (k, v) in s.lines().filter_map(|l| l.split_once('=')) {
            match k {
                "when" => p.when = v.into(),
                "instead" => p.instead = v.into(),
                "ignore" => p.ignore.push(v.into()),
                _ => {}
            }
        }
        p
    }

    fn render(&self) -> String {
        let mut s = format!("when={}\ninstead={}\n", self.when, self.instead);
        for i in &self.ignore {
            s += &format!("ignore={i}\n");
        }
        s
    }

    /// The input to open while `default` is the system's choice: the saved one, only for that same default.
    pub fn pick(&self, default: &str) -> Option<String> {
        (!self.instead.is_empty() && self.when == default).then(|| self.instead.clone())
    }
}

/// The input to offer for a dead one: the loudest that hears a room, never a loopback of the speakers.
pub fn candidate(found: &[(String, f32)]) -> Option<String> {
    found.iter().filter(|(n, p)| *p >= LIVE && !loopback(n)).max_by(|a, b| a.1.total_cmp(&b.1)).map(|(n, _)| n.clone())
}

// shortcut: the names drivers give a speaker loopback; a renamed one could still be offered (the user sees the
// name and can refuse), upgrade to the endpoint's form factor via the OS API if that shows up.
fn loopback(name: &str) -> bool {
    let n = name.to_lowercase();
    ["stereo mix", "what u hear", "wave out mix", "loopback", "monitor of"].iter().any(|k| n.contains(k))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pref_round_trips_and_picks_only_for_its_default() {
        let p = Pref { when: "Microphone (Realtek)".into(), instead: "Microphone Array".into(), ignore: vec!["Headset".into()] };
        assert_eq!(Pref::parse(&p.render()), p);
        assert_eq!(p.pick("Microphone (Realtek)").as_deref(), Some("Microphone Array"));
        assert_eq!(p.pick("Headset"), None); // a new default is followed
        assert_eq!(Pref::default().pick(""), None);
    }

    #[test]
    fn candidate_is_the_loudest_live_input_but_no_loopback() {
        let found = [("Stereo Mix (Realtek)".to_string(), 0.5), ("Microphone Array".into(), 0.024), ("USB Mic".into(), 0.003)];
        assert_eq!(candidate(&found).as_deref(), Some("Microphone Array"));
        assert_eq!(candidate(&[("Mic".into(), 0.001)]), None); // nothing that hears a room: nothing to offer
    }
}
