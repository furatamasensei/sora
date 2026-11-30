//! Bluetooth bridge to the companion phone app. The phone connects (GATT), says hello with the tools it
//! offers (messages, calls, calendar, music, navigation…) and sends GPS fixes; the glasses (or the
//! laptop through them) call those tools. Newline-delimited JSON both ways, so the Dart side stays tiny:
//!
//! phone → glasses (write `RX`):  {"t":"hello","device":"Pixel 8","tools":[…]}  {"t":"result","id":7,"ok":true,"text":"…"}
//!                                {"t":"loc","lat":-7.6,"lon":111.9}
//! glasses → phone (notify `TX`): {"t":"call","id":7,"name":"telepon","args":{…}}
//!                                {"t":"scan","w":80,"h":60,"px":"<base64 gray>"}  (unpaired: what the camera sees)
//!
//! Without a phone connected none of these tools are offered, so the glasses never wait on one.
use esp32_nimble::utilities::mutex::Mutex as NimbleMutex;
use esp32_nimble::utilities::BleUuid;
use esp32_nimble::{BLECharacteristic, BLEDevice, NimbleProperties};
use serde_json::{json, Value};
use std::collections::HashMap;
use std::sync::mpsc::{sync_channel, SyncSender};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::Duration;

pub const SERVICE: &str = "5a1e0001-6c75-4a1d-9b2e-736f72615f68";
pub const RX: &str = "5a1e0002-6c75-4a1d-9b2e-736f72615f68";
pub const TX: &str = "5a1e0003-6c75-4a1d-9b2e-736f72615f68";

#[derive(Default)]
struct State {
    device: Option<String>,
    tools: Vec<Value>,
    pending: HashMap<u32, SyncSender<(bool, String)>>,
    next_id: u32,
    rx: Vec<u8>,
    /// Negotiated ATT MTU, learned from the phone's writes (it writes "hello" right after negotiating).
    mtu: usize,
}

static STATE: Mutex<Option<State>> = Mutex::new(None);
static TX_CHAR: OnceLock<Arc<NimbleMutex<BLECharacteristic>>> = OnceLock::new();
/// Complete lines from the phone, parsed off the NimBLE host task: its 4 KB stack overflowed (board
/// reset) parsing the tool list inside the write callback.
static LINES: OnceLock<SyncSender<Vec<u8>>> = OnceLock::new();

fn with<R>(f: impl FnOnce(&mut State) -> R) -> R {
    let mut g = STATE.lock().unwrap();
    f(g.get_or_insert_with(State::default))
}

/// GATT service for the phone. Call once, from a thread with an internal-RAM stack (NimBLE touches NVS).
pub fn init() -> Result<(), String> {
    let server = BLEDevice::take().get_server();
    server.on_disconnect(|_, _| {
        // Pending calls fail fast instead of waiting for their timeout.
        with(|s| {
            *s = State { next_id: s.next_id, mtu: 23, ..Default::default() };
        });
    });
    let uuid = |s: &str| BleUuid::from_uuid128_string(s).map_err(|e| format!("{e:?}"));
    let service = server.create_service(uuid(SERVICE)?);
    let rx = service.lock().create_characteristic(uuid(RX)?, NimbleProperties::WRITE | NimbleProperties::WRITE_NO_RSP);
    rx.lock().on_write(|args| {
        let mtu = args.desc().mtu() as usize;
        with(|s| s.mtu = mtu);
        feed(args.recv_data());
    });
    let tx = service.lock().create_characteristic(uuid(TX)?, NimbleProperties::NOTIFY | NimbleProperties::READ);
    let _ = TX_CHAR.set(tx);
    server.start().map_err(|e| format!("GATT: {e:?}"))?;
    Ok(())
}

/// Parser thread for the phone's lines (spawn with a PSRAM stack: it never touches flash).
pub fn spawn_parser() -> anyhow::Result<()> {
    let (tx, rx) = sync_channel::<Vec<u8>>(8);
    let _ = LINES.set(tx);
    std::thread::Builder::new().stack_size(12 * 1024).spawn(move || {
        for l in rx {
            handle(&l);
        }
    })?;
    Ok(())
}

/// Runs in the NimBLE host task: only buffer bytes and hand complete lines over.
fn feed(bytes: &[u8]) {
    let lines: Vec<Vec<u8>> = with(|s| {
        s.rx.extend_from_slice(bytes);
        let mut out = vec![];
        while let Some(i) = s.rx.iter().position(|&b| b == b'\n') {
            out.push(s.rx.drain(..=i).collect());
        }
        if s.rx.len() > 64 * 1024 {
            s.rx.clear(); // garbage without newlines: resync
        }
        out
    });
    for l in lines {
        if let Some(q) = LINES.get() {
            let _ = q.try_send(l);
        }
    }
}

fn handle(l: &[u8]) {
    {
        let Ok(v) = serde_json::from_slice::<Value>(l) else { return };
        match v["t"].as_str() {
            Some("hello") => with(|s| {
                s.device = Some(v["device"].as_str().unwrap_or("HP").to_string());
                s.tools = v["tools"].as_array().cloned().unwrap_or_default();
            }),
            Some("result") => {
                let id = v["id"].as_u64().unwrap_or(0) as u32;
                if let Some(tx) = with(|s| s.pending.remove(&id)) {
                    let _ = tx.send((v["ok"].as_bool().unwrap_or(false), v["text"].as_str().unwrap_or("").to_string()));
                }
            }
            Some("loc") => {
                if let (Some(lat), Some(lon)) = (v["lat"].as_f64(), v["lon"].as_f64()) {
                    PLACE.put(lat, lon);
                }
            }
            _ => {}
        }
    }
}

pub fn device() -> Option<String> {
    with(|s| s.device.clone())
}

pub fn tools() -> Vec<Value> {
    with(|s| if s.device.is_some() { s.tools.clone() } else { vec![] })
}

/// The user's position, from the phone: pushed once on connect, asked for (`lokasi_sekarang`) when a nearby search
/// needs a fresh one. The phone holds no GPS stream for us.
static PLACE: sora_core::place::Place = sora_core::place::Place::new();

/// A fresh fix for a nearby search: the cached one while fresh, else one asked from the connected phone.
pub fn location() -> Option<(f64, f64)> {
    PLACE.fresh(|| {
        device()?;
        call("lokasi_sekarang", &json!({}), Duration::from_secs(10)).ok().and_then(|t| sora_core::place::parse_fix(&t))
    })
}

/// The last known fix of any age; never asks the phone (prompt, device info).
pub fn location_cached() -> Option<(f64, f64)> {
    PLACE.cached()
}

/// Sends `msg` with a fresh `id`; the phone's `result` for that id arrives on the returned channel.
fn request(mut msg: Value) -> Result<(u32, std::sync::mpsc::Receiver<(bool, String)>), String> {
    let (tx, rx) = sync_channel(1);
    let id = with(|s| {
        s.next_id = s.next_id.wrapping_add(1);
        s.pending.insert(s.next_id, tx);
        s.next_id
    });
    if device().is_none() {
        with(|s| s.pending.remove(&id));
        return Err("HP tidak terhubung".into());
    }
    msg["id"] = id.into();
    if let Err(e) = send_line(&msg.to_string()) {
        with(|s| s.pending.remove(&id));
        return Err(e);
    }
    Ok((id, rx))
}

/// Runs a phone tool and waits for its answer (the phone may need to show a dialog or start an app).
pub fn call(name: &str, args: &Value, timeout: Duration) -> Result<String, String> {
    let (id, rx) = request(json!({"t": "call", "name": name, "args": args}))?;
    match rx.recv_timeout(timeout) {
        Ok((true, text)) => Ok(text),
        Ok((false, text)) => Err(text),
        Err(_) => {
            with(|s| s.pending.remove(&id));
            Err("HP tidak menjawab".into())
        }
    }
}

/// Owner check on the phone (it runs the voice model; the glasses can't): sends the features of the
/// utterance's first 1.5 s part, quantized, with the voiceprint. The phone's result text is the similarity.
pub fn verify(pcm: &[i16], voiceprint: &str) -> Result<std::sync::mpsc::Receiver<(bool, String)>, String> {
    use base64::Engine;
    use sora_core::voice;
    let first = voice::parts(pcm).into_iter().next().ok_or("ucapan kosong")?;
    let (f, n) = voice::features(first);
    if n < voice::MIN_FRAMES {
        return Err("ucapan terlalu pendek".into());
    }
    let b64 = base64::engine::general_purpose::STANDARD.encode(voice::quantize(&f));
    request(json!({"t": "voice", "n": n, "f": b64, "vp": voiceprint})).map(|(_, rx)| rx)
}

/// One JSON line as notifications no bigger than the negotiated MTU allows.
pub fn send_line(line: &str) -> Result<(), String> {
    let ch = TX_CHAR.get().ok_or("jembatan HP belum siap")?;
    let mtu = with(|s| s.mtu).max(23);
    let mut data = line.as_bytes().to_vec();
    data.push(b'\n');
    for chunk in data.chunks(mtu.saturating_sub(3).max(20)) {
        ch.lock().set_value(chunk).notify();
        std::thread::sleep(Duration::from_millis(8)); // let the stack drain its notify queue
    }
    Ok(())
}
