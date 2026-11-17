//! Record the board mic to a WAV: `cargo run --example mic -- /dev/ttyACM0 [secs] [out.wav] [cam]`
//! With `cam`, the camera streams at the same time (checks that audio has no gaps under video load).
use protocol::*;
use std::io::{Read, Write};
use std::time::{Duration, Instant};

fn main() {
    let a: Vec<String> = std::env::args().collect();
    let secs: u64 = a.get(2).and_then(|s| s.parse().ok()).unwrap_or(3);
    let out = a.get(3).cloned().unwrap_or("mic.wav".into());
    let mut port = serialport::new(&a[1], BAUD).timeout(Duration::from_millis(50)).open().expect("open port");
    let _ = port.write_request_to_send(false);
    let _ = port.write_data_terminal_ready(false);
    let cam = a.get(4).is_some_and(|s| s == "cam");
    if cam {
        port.write_all(&encode(&Request::CamWatch(true))).unwrap();
    }
    port.write_all(&encode(&Request::Mic(true))).unwrap();
    let (mut d, mut buf, t0) = (Deframer::default(), vec![0u8; 65536], Instant::now());
    let mut pcm = vec![];
    while t0.elapsed() < Duration::from_secs(secs) {
        let n = port.read(&mut buf).unwrap_or(0);
        d.push::<Response>(&buf[..n], |m| match m {
            Some(Response::Audio(b)) => pcm.extend_from_slice(&b),
            Some(r) => println!("{r:?}"),
            None => {}
        });
    }
    port.write_all(&encode(&Request::Mic(false))).unwrap();
    if cam {
        port.write_all(&encode(&Request::CamWatch(false))).unwrap();
    }

    let s: Vec<i16> = pcm.chunks_exact(2).map(|c| i16::from_le_bytes([c[0], c[1]])).collect();
    let peak = s.iter().map(|v| v.unsigned_abs()).max().unwrap_or(0);
    let rms = (s.iter().map(|&v| (v as f64).powi(2)).sum::<f64>() / s.len().max(1) as f64).sqrt();
    let zeros = s.iter().filter(|&&v| v == 0).count();
    println!(
        "{} samples ({:.2} s, expected {secs} s) · peak {peak} · rms {rms:.0} · zeros {zeros}",
        s.len(),
        s.len() as f32 / MIC_RATE as f32
    );

    std::fs::write(&out, wav(&pcm)).unwrap();
    println!("saved {out}");
}
