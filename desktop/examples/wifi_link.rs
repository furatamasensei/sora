//! Talk to the glasses over WiFi instead of USB: `cargo run --example wifi_link -- 192.168.1.20`
use protocol::*;
use std::io::{Read, Write};
use std::time::{Duration, Instant};

fn main() {
    let ip = std::env::args().nth(1).expect("IP kacamata");
    let t0 = Instant::now();
    let mut s = std::net::TcpStream::connect((ip.as_str(), TCP_PORT)).expect("connect");
    s.set_read_timeout(Some(Duration::from_millis(200))).unwrap();
    println!("tersambung dalam {} ms", t0.elapsed().as_millis());
    s.write_all(&encode(&Request::GetInfo)).unwrap();
    s.write_all(&encode(&Request::Ping(7))).unwrap();
    let (mut d, mut buf, t) = (Deframer::default(), vec![0u8; 65536], Instant::now());
    while t.elapsed() < Duration::from_secs(3) {
        let n = s.read(&mut buf).unwrap_or(0);
        d.push::<Response>(&buf[..n], |m| match m {
            Some(Response::Info(i)) => println!("Info: {} · RAM bebas {} KB (min {}) · ip {:?} · asisten: {}", i.fw_version, i.heap_free / 1024, i.heap_min_free / 1024, i.ip, i.assistant),
            Some(Response::Pong(n)) => println!("Pong({n}) setelah {} ms", t.elapsed().as_millis()),
            Some(Response::Log(l)) => println!("log: {l}"),
            _ => {}
        });
    }
}
