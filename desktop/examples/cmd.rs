//! Send one request and print replies: `cargo run --example cmd -- /dev/ttyACM0 <adv-on|adv-off|ble-scan|wifi-scan|info|photo|setconfig FILE|listen SECS|extra-tools|extra-call NAME JSON> [secs]`
//! `photo`: assistant camera path (UXGA watch, mark, fetch + save to SD); writes JPEGs to cwd.
use protocol::*;
use std::io::{Read, Write};
use std::time::{Duration, Instant};

fn main() {
    let a: Vec<String> = std::env::args().collect();
    let req = match a.get(2).map(String::as_str) {
        Some("adv-on") => Request::BleAdvertise(true),
        Some("adv-off") => Request::BleAdvertise(false),
        Some("ble-scan") => Request::BleScan { seconds: 8 },
        Some("wifi-scan") => Request::WifiScan,
        Some("extra-tools") => Request::ExtraTools,
        Some("extra-call") => Request::ExtraCall { id: 1, name: a[3].clone(), args: a.get(4).cloned().unwrap_or("{}".into()) },
        Some("setconfig") => Request::SetConfig(std::fs::read_to_string(&a[3]).expect("file .env")),
        _ => Request::GetInfo,
    };
    let secs: u64 = if a.get(2).is_some_and(|s| s == "setconfig") { 3 } else if a.get(2).is_some_and(|s| s == "extra-call") { 8 } else { a.get(3).and_then(|s| s.parse().ok()).unwrap_or(3) };
    let mut port = serialport::new(&a[1], BAUD).timeout(Duration::from_millis(50)).open().expect("open port");
    let _ = port.write_request_to_send(false);
    let _ = port.write_data_terminal_ready(false);
    if a.get(2).is_some_and(|s| s == "listen") {
        // Read-only: any request would count as "app connected" and pause the standalone assistant.
        let (mut d, mut buf, t0) = (Deframer::default(), vec![0u8; 1 << 20], Instant::now());
        while t0.elapsed() < Duration::from_secs(secs) {
            let n = port.read(&mut buf).unwrap_or(0);
            d.push::<Response>(&buf[..n], |m| match m {
                Some(Response::Log(l)) => println!("{l}"),
                Some(Response::Audio(_)) | None => {}
                Some(r) => println!("{r:?}"),
            });
        }
        return;
    }
    if a.get(2).is_some_and(|s| s == "photo") {
        let (mut d, mut buf) = (Deframer::default(), vec![0u8; 1 << 20]);
        let mut pump = |port: &mut Box<dyn serialport::SerialPort>, secs: f32, stop: &dyn Fn(&Response) -> bool| {
            let t0 = Instant::now();
            let mut got = vec![];
            while t0.elapsed().as_secs_f32() < secs {
                let n = port.read(&mut buf).unwrap_or(0);
                let mut done = false;
                d.push::<Response>(&buf[..n], |m| {
                    if let Some(r) = m {
                        if stop(&r) {
                            done = true;
                        }
                        got.push((t0.elapsed(), r));
                    }
                });
                if done {
                    break;
                }
            }
            got
        };
        port.write_all(&encode(&Request::CamWatch(true))).unwrap();
        let got = pump(&mut port, 4.0, &|_| false);
        for (t, r) in &got {
            if let Response::Log(l) | Response::Error(l) = r {
                println!("  {}ms board: {l}", t.as_millis());
            }
        }
        port.write_all(&encode(&Request::CamMark { id: 7, ago_ms: 300 })).unwrap();
        let name = format!("IMG_test_{}.jpg", std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap().as_secs());
        port.write_all(&encode(&Request::CamPhoto { id: 7, save: Some(name) })).unwrap();
        let got = pump(&mut port, 8.0, &|r| matches!(r, Response::Photo { .. }));
        for (t, r) in got {
            match r {
                Response::Photo { id, width, height, jpeg, saved } => {
                    let _ = std::fs::write("photo.jpg", &jpeg);
                    println!("photo #{id} {width}x{height} {} KB after {} ms, saved: {saved:?}", jpeg.len() / 1024, t.as_millis());
                }
                Response::Log(l) | Response::Error(l) => println!("  board: {l}"),
                _ => {}
            }
        }
        port.write_all(&encode(&Request::CamWatch(false))).unwrap();
        return;
    }
    port.write_all(&encode(&req)).unwrap();
    let (mut d, mut buf, t0) = (Deframer::default(), vec![0u8; 65536], Instant::now());
    while t0.elapsed() < Duration::from_secs(secs) {
        let n = port.read(&mut buf).unwrap_or(0);
        d.push::<Response>(&buf[..n], |m| {
            if let Some(r) = m {
                println!("{r:?}");
            }
        });
    }
}
