//! Pretend to be the companion phone over Bluetooth (tests the glasses' phone bridge without a phone):
//! `cargo run --release --example fake_phone -- [secs]`. Offers one tool, `tes_hp`, that echoes its args.
use btleplug::api::{Central, Manager as _, Peripheral as _, ScanFilter, WriteType};
use btleplug::platform::Manager;
use futures::StreamExt;
use std::time::Duration;

const SVC: &str = "5a1e0001-6c75-4a1d-9b2e-7975695f6869";
const RX: &str = "5a1e0002-6c75-4a1d-9b2e-7975695f6869";
const TX: &str = "5a1e0003-6c75-4a1d-9b2e-7975695f6869";

#[tokio::main(flavor = "current_thread")]
async fn main() {
    let secs: u64 = std::env::args().nth(1).and_then(|s| s.parse().ok()).unwrap_or(40);
    let m = Manager::new().await.unwrap();
    let c = m.adapters().await.unwrap().into_iter().next().expect("adapter");
    c.start_scan(ScanFilter::default()).await.unwrap();
    let p = loop {
        tokio::time::sleep(Duration::from_millis(500)).await;
        let mut found = None;
        for p in c.peripherals().await.unwrap() {
            if let Ok(Some(pr)) = p.properties().await {
                if pr.manufacturer_data.get(&0xFFFF).is_some_and(|d| d.first() == Some(&b'Y')) {
                    found = Some(p);
                }
            }
        }
        if let Some(p) = found {
            break p;
        }
    };
    c.stop_scan().await.ok();
    p.connect().await.expect("connect");
    p.discover_services().await.unwrap();
    let chars = p.characteristics();
    let rx = chars.iter().find(|ch| ch.uuid.to_string() == RX).expect("rx char").clone();
    let tx = chars.iter().find(|ch| ch.uuid.to_string() == TX).expect("tx char").clone();
    assert!(p.services().iter().any(|s| s.uuid.to_string() == SVC));
    p.subscribe(&tx).await.unwrap();
    println!("diag read tx: {:?}", p.read(&tx).await.map(|v| v.len()));
    println!("diag write rx (with response): {:?}", p.write(&rx, b"{}\n", WriteType::WithResponse).await);
    println!("diag write rx (no response): {:?}", p.write(&rx, b"{}\n", WriteType::WithoutResponse).await);
    println!("chars: {:?}", chars.iter().map(|c| (c.uuid.to_string(), c.properties)).collect::<Vec<_>>());
    let write = |line: String| {
        let p = p.clone();
        let rx = rx.clone();
        async move {
            let mut data = line.into_bytes();
            data.push(b'\n');
            for (i, chunk) in data.chunks(18).enumerate() {
                if let Err(e) = p.write(&rx, chunk, WriteType::WithResponse).await {
                    println!("tulis potongan #{i} dari {} gagal: {e}", data.len().div_ceil(18));
                    return;
                }
            }
        }
    };
    let tool = serde_json::json!({"type": "function", "function": {"name": "tes_hp", "description": "tool uji (dari HP)",
        "parameters": {"type": "object", "properties": {"x": {"type": "string"}}}}});
    write(serde_json::json!({"t": "hello", "device": "HP tiruan", "tools": [tool]}).to_string()).await;
    write(serde_json::json!({"t": "loc", "lat": -7.6053, "lon": 111.9036}).to_string()).await;
    println!("tersambung ke kacamata, hello + lokasi terkirim");
    let mut notes = p.notifications().await.unwrap();
    let mut buf = Vec::new();
    let end = tokio::time::Instant::now() + Duration::from_secs(secs);
    while let Ok(Some(n)) = tokio::time::timeout_at(end, notes.next()).await {
        buf.extend_from_slice(&n.value);
        while let Some(i) = buf.iter().position(|&b| b == b'\n') {
            let line: Vec<u8> = buf.drain(..=i).collect();
            let v: serde_json::Value = serde_json::from_slice(&line).unwrap_or_default();
            println!("panggilan: {v}");
            let reply = serde_json::json!({"t": "result", "id": v["id"], "ok": true, "text": format!("HP tiruan menerima {}", v["args"])});
            write(reply.to_string()).await;
        }
    }
    p.disconnect().await.ok();
}
