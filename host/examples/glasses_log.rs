//! Reads the glasses over USB: asks `GetInfo` every 2 s and prints their `Log`s and assistant status.
//! `cargo run -p sora-host --example glasses_log -- /dev/ttyACM0 [seconds]`
use protocol::{BAUD, Deframer, Request, Response, encode};
use std::io::{Read, Write};
use std::time::{Duration, Instant};

fn main() {
    let mut args = std::env::args().skip(1);
    let port = args.next().unwrap_or("/dev/ttyACM0".into());
    let secs: u64 = args.next().and_then(|s| s.parse().ok()).unwrap_or(u64::MAX);
    let mut p = serialport::new(&port, BAUD).timeout(Duration::from_millis(50)).open().expect("open port");
    // Release RTS before DTR so the auto-reset circuit leaves the chip running (see host/src/link.rs).
    let _ = p.write_request_to_send(false);
    let _ = p.write_data_terminal_ready(false);
    let (t0, mut asked, mut d, mut buf) = (Instant::now(), None::<Instant>, Deframer::default(), [0u8; 4096]);
    while t0.elapsed().as_secs() < secs {
        if asked.is_none_or(|t| t.elapsed() > Duration::from_secs(2)) {
            asked = Some(Instant::now());
            let _ = p.write_all(&encode(&Request::GetInfo));
        }
        let n = p.read(&mut buf).unwrap_or(0);
        d.push::<Response>(&buf[..n], |m| match m {
            Some(Response::Log(s)) => println!("{:6.1}s log: {s}", t0.elapsed().as_secs_f32()),
            Some(Response::Info(i)) => println!(
                "{:6.1}s info: up {} ms, {} °C, reset {}, paired {}, assistant: {}",
                t0.elapsed().as_secs_f32(),
                i.uptime_ms,
                i.temp_c.map_or("-".into(), |t| format!("{t:.0}")),
                i.reset_reason,
                i.paired,
                i.assistant
            ),
            _ => {}
        });
    }
}
