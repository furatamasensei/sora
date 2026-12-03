//! "Are the glasses near this computer?" from their Bluetooth beacon: the app is the brain only while it
//! hears them well; walk away (laptop left on at home) and the app steps back so the glasses run Sora
//! themselves. The beacon also carries the glasses' WiFi address for the cable-free link.
use btleplug::api::{Central, CentralEvent, Manager as _, Peripheral as _, ScanFilter};
use btleplug::platform::Manager;
use futures::StreamExt;
use protocol::BEACON_TAG;
use std::net::Ipv4Addr;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

/// Not heard for this long = out of range.
const LOST_AFTER: Duration = Duration::from_secs(8);
/// A weak or missing signal must last this long before "near" turns "away": single weak readings come
/// and go even with the glasses on the desk, and each flip would hand the brain to the glasses.
const AWAY_GRACE: Duration = Duration::from_secs(3);

#[derive(Default, Clone, Debug)]
pub struct Seen {
    /// Bluetooth works on this computer (else presence is unknown and the app behaves as before).
    pub scanning: bool,
    pub error: Option<String>,
    pub last: Option<Instant>,
    /// Smoothed signal strength (dBm).
    pub rssi: Option<f32>,
    pub ip: Option<Ipv4Addr>,
    pub mac: Option<String>,
}

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum State {
    /// No Bluetooth here: can't tell, so act as if near.
    Unknown,
    Near,
    Away,
}

pub struct Presence {
    seen: Arc<Mutex<Seen>>,
    /// Weakest signal still counted as "near" (dBm); `PRESENCE_RSSI` in .env.
    pub threshold: f32,
    state: State,
    born: Instant,
    weak_since: Option<Instant>,
}

impl Presence {
    pub fn spawn(notify: crate::Notify, threshold: f32) -> Self {
        let seen = Arc::new(Mutex::new(Seen::default()));
        let s = seen.clone();
        std::thread::spawn(move || {
            let rt = match tokio::runtime::Builder::new_current_thread().enable_all().build() {
                Ok(rt) => rt,
                Err(e) => {
                    s.lock().unwrap().error = Some(e.to_string());
                    return;
                }
            };
            if let Err(e) = rt.block_on(scan(s.clone(), notify)) {
                let mut g = s.lock().unwrap();
                g.scanning = false;
                g.error = Some(e);
            }
        });
        Self { seen, threshold, state: State::Unknown, born: Instant::now(), weak_since: None }
    }

    /// No scan at all: presence stays [`State::Unknown`], so the computer is the brain (glasses not shipped yet).
    pub fn off(threshold: f32) -> Self {
        Self { seen: Arc::default(), threshold, state: State::Unknown, born: Instant::now(), weak_since: None }
    }

    pub fn seen(&self) -> Seen {
        self.seen.lock().unwrap().clone()
    }

    /// Current verdict, with 6 dB of hysteresis so standing at the edge doesn't flip it back and forth.
    pub fn update(&mut self) -> State {
        let s = self.seen();
        let raw = match (s.scanning, s.last, s.rssi) {
            (false, _, _) => State::Unknown,
            // Just started: Bluetooth here takes ~5 s to report a fresh signal (BlueZ may first hand out a
            // stale cached one), so don't call the glasses away before it had the full window.
            _ if self.state == State::Unknown && self.born.elapsed() < LOST_AFTER && s.rssi.is_none_or(|r| r < self.threshold) => {
                State::Unknown
            }
            (true, Some(t), Some(r)) if t.elapsed() < LOST_AFTER => match self.state {
                State::Away if r < self.threshold + 6.0 => State::Away,
                State::Near | State::Unknown if r < self.threshold => State::Away,
                _ => State::Near,
            },
            _ => State::Away,
        };
        self.weak_since = if raw == State::Away { Some(self.weak_since.unwrap_or_else(Instant::now)) } else { None };
        let held = self.weak_since.is_some_and(|t| t.elapsed() >= AWAY_GRACE);
        // Also from Unknown: at startup BlueZ may report a stale cached RSSI before a fresh one arrives.
        self.state = if raw == State::Away && self.state != State::Away && !held { self.state } else { raw };
        self.state
    }
}

async fn scan(seen: Arc<Mutex<Seen>>, notify: crate::Notify) -> Result<(), String> {
    let manager = Manager::new().await.map_err(|e| format!("Bluetooth: {e}"))?;
    let central = manager.adapters().await.map_err(|e| e.to_string())?.into_iter().next().ok_or("tidak ada adapter Bluetooth")?;
    let mut events = central.events().await.map_err(|e| e.to_string())?;
    central.start_scan(ScanFilter::default()).await.map_err(|e| format!("scan Bluetooth: {e}"))?;
    seen.lock().unwrap().scanning = true;
    let mut tick = tokio::time::interval(LOST_AFTER);
    loop {
        let ev = tokio::select! {
            ev = events.next() => match ev { Some(ev) => ev, None => break },
            _ = tick.tick() => {
                // BlueZ can drop discovery on its own (seen: "Wrong size of start discovery return parameters"
                // after a BT mouse reconnect) and never resumes; restart it while the beacon is silent.
                if seen.lock().unwrap().last.is_none_or(|t| t.elapsed() >= LOST_AFTER) {
                    let _ = central.start_scan(ScanFilter::default()).await;
                }
                continue;
            }
        };
        let id = match ev {
            CentralEvent::DeviceDiscovered(id) | CentralEvent::DeviceUpdated(id) | CentralEvent::ManufacturerDataAdvertisement { id, .. } => id,
            _ => continue,
        };
        let Ok(p) = central.peripheral(&id).await else { continue };
        let Ok(Some(props)) = p.properties().await else { continue };
        let Some(d) = props.manufacturer_data.get(&0xFFFF) else { continue };
        if d.len() < 6 || d[0] != BEACON_TAG {
            continue;
        }
        let mut g = seen.lock().unwrap();
        g.last = Some(Instant::now());
        if let Some(r) = props.rssi {
            // Smooth: single packets swing ±5 dB with body position.
            g.rssi = Some(g.rssi.map_or(r as f32, |old| old * 0.7 + r as f32 * 0.3));
        }
        let ip = Ipv4Addr::new(d[2], d[3], d[4], d[5]);
        g.ip = (!ip.is_unspecified()).then_some(ip);
        g.mac = Some(props.address.to_string());
        drop(g);
        notify();
    }
    Err("scan Bluetooth berhenti".into())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn with(p: &mut Presence, rssi: Option<f32>, ago: Duration) -> State {
        *p.seen.lock().unwrap() = Seen { scanning: true, last: Some(Instant::now() - ago), rssi, ..Default::default() };
        p.update()
    }

    #[test]
    fn near_away_with_hysteresis() {
        let mut p = Presence { seen: Default::default(), threshold: -85.0, state: State::Unknown, born: Instant::now(), weak_since: None };
        assert_eq!(p.update(), State::Unknown); // no Bluetooth
        *p.seen.lock().unwrap() = Seen { scanning: true, ..Default::default() };
        assert_eq!(p.update(), State::Unknown); // scanning, not heard yet: don't decide
        assert_eq!(with(&mut p, Some(-95.0), Duration::ZERO), State::Unknown); // startup: weak/stale reading waits
        assert_eq!(with(&mut p, Some(-60.0), Duration::ZERO), State::Near);
        assert_eq!(with(&mut p, Some(-88.0), Duration::ZERO), State::Near); // one weak reading: grace
        p.weak_since = Some(Instant::now() - AWAY_GRACE);
        assert_eq!(with(&mut p, Some(-88.0), Duration::ZERO), State::Away); // weak for the whole grace
        assert_eq!(with(&mut p, Some(-82.0), Duration::ZERO), State::Away); // not yet 6 dB back
        assert_eq!(with(&mut p, Some(-78.0), Duration::ZERO), State::Near);
        assert_eq!(with(&mut p, Some(-60.0), Duration::from_secs(9)), State::Near); // not heard: grace starts
        p.weak_since = Some(Instant::now() - AWAY_GRACE);
        assert_eq!(with(&mut p, Some(-60.0), Duration::from_secs(9)), State::Away); // not heard for long
    }
}
