//! Watch the glasses' Bluetooth presence: `cargo run --release --example presence -- [secs] [threshold_dbm]`
#[path = "../src/presence.rs"]
mod presence;

fn main() {
    let a: Vec<String> = std::env::args().collect();
    let secs: u64 = a.get(1).and_then(|s| s.parse().ok()).unwrap_or(15);
    let thr: f32 = a.get(2).and_then(|s| s.parse().ok()).unwrap_or(-85.0);
    let mut p = presence::Presence::spawn(egui::Context::default(), thr);
    for i in 0..secs {
        std::thread::sleep(std::time::Duration::from_secs(1));
        let st = p.update();
        let s = p.seen();
        println!(
            "{i:3}s {st:?}  rssi {:?}  terakhir {:?} lalu  ip {:?}  mac {:?}  {}",
            s.rssi.map(|r| r.round()),
            s.last.map(|t| t.elapsed().as_millis()),
            s.ip,
            s.mac,
            s.error.unwrap_or_default()
        );
    }
}
