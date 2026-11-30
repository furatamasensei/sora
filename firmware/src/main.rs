//! ESP32-S3 voice-assistant firmware: mic, camera, SD card and BOOT button for the desktop app over
//! UART0 (CH343, 2 Mbaud). WiFi and BLE are kept for upcoming device-to-device links.
mod camera;
mod engine;
mod led;
mod net;
mod pairing;
mod phone;

use esp32_nimble::{BLEAdvertisementData, BLEDevice, BLEScan};
use esp_idf_svc::eventloop::EspSystemEventLoop;
use esp_idf_svc::hal::cpu::Core;
use esp_idf_svc::hal::delay::TickType;
use esp_idf_svc::hal::gpio::{AnyIOPin, Gpio38, Gpio39, Gpio40, PinDriver, Pull};
use esp_idf_svc::hal::i2s::{config::{Config as I2sConfig, DataBitWidth, SlotMode, StdClkConfig, StdConfig, StdGpioConfig, StdSlotConfig}, I2sDriver, I2sTx};
use esp_idf_svc::hal::modem::Modem;
use esp_idf_svc::hal::peripherals::Peripherals;
use esp_idf_svc::hal::sd::mmc::{SdMmcHostConfiguration, SdMmcHostDriver, SDMMC1};
use esp_idf_svc::hal::sd::{SdCardConfiguration, SdCardDriver};
use esp_idf_svc::hal::task::block_on;
use esp_idf_svc::hal::task::thread::{MallocCap, ThreadSpawnConfiguration};
use esp_idf_svc::hal::temp_sensor::{TempSensorConfig, TempSensorDriver};
use esp_idf_svc::hal::uart::{config::Config as UartConfig, UartDriver, UartTxDriver};
use esp_idf_svc::hal::units::Hertz;
use esp_idf_svc::nvs::EspDefaultNvsPartition;
use esp_idf_svc::sys;
use esp_idf_svc::wifi::{AuthMethod, BlockingWifi, ClientConfiguration, Configuration, EspWifi};
use protocol::*;
use std::collections::{BTreeMap, VecDeque};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

const FW_VERSION: &str = concat!("assistant-fw ", env!("CARGO_PKG_VERSION"), " (Rust)");

static WATCH: AtomicBool = AtomicBool::new(false);
/// Phone tool calls coming from the app, run by the phone worker thread.
static PHONE_Q: std::sync::OnceLock<std::sync::mpsc::SyncSender<(u32, String, String)>> = std::sync::OnceLock::new();
/// Reply audio from the app, played by its own thread so the request loop never blocks on I2S.
static SAY_Q: std::sync::OnceLock<std::sync::mpsc::SyncSender<SayMsg>> = std::sync::OnceLock::new();

/// One item for the speaker thread: a PCM chunk, or the end of the clip (play out the DMA tail).
enum SayMsg {
    Pcm(Vec<u8>),
    End,
}
static MIC: AtomicBool = AtomicBool::new(false);

/// One full-resolution frame kept on the board.
#[derive(Clone)]
struct Shot {
    ts: i64,
    w: u16,
    h: u16,
    jpeg: Arc<Vec<u8>>,
}

/// Last ~3 s of frames (PSRAM), so the photo can be the one from the moment the user stopped talking.
type Ring = Arc<Mutex<VecDeque<Shot>>>;
const RING_US: i64 = 3_000_000;
/// UXGA frames are ~140 KB at ~10 fps: cap the ring so it can't eat the PSRAM WiFi/BLE need.
const RING_BYTES: usize = 3 << 20;

/// Where responses go: always the USB UART, plus the app connected over WiFi (TCP), if any.
struct Link {
    uart: Mutex<UartTxDriver<'static>>,
    /// Shared, not cloned: `try_clone` (dup) isn't supported on ESP-IDF sockets and reset every connection.
    tcp: Mutex<Option<Arc<std::net::TcpStream>>>,
}

type Tx = Arc<Link>;

fn send(tx: &Tx, r: &Response) {
    use std::io::Write;
    let buf = encode(r);
    {
        let mut t = tx.uart.lock().unwrap();
        let mut off = 0;
        while off < buf.len() {
            match t.write(&buf[off..]) {
                Ok(n) => off += n,
                Err(_) => break,
            }
        }
    }
    let mut c = tx.tcp.lock().unwrap();
    if c.as_ref().is_some_and(|s| (&**s).write_all(&buf).is_err()) {
        *c = None; // app went away; it reconnects when it can
    }
}

/// Handles one request from the app (USB or WiFi) and sends the answer.
fn serve(board: &Arc<Mutex<Board>>, tx: &Tx, req: Option<Request>) {
    // Any request means a companion app is near and is the brain; standalone waits.
    engine::HOST_SEEN_MS.store(engine::now_ms(), Ordering::Relaxed);
    let resp = match req {
        Some(req) => board.lock().unwrap().handle(req),
        None => Response::Error("frame rusak (CRC)".into()),
    };
    send(tx, &resp);
}

fn now_us() -> i64 {
    unsafe { sys::esp_timer_get_time() }
}

struct SdPins {
    slot: SDMMC1<'static>,
    cmd: Gpio38<'static>,
    clk: Gpio39<'static>,
    d0: Gpio40<'static>,
}

struct Board {
    tx: Tx,
    temp: Option<TempSensorDriver<'static>>,
    sd: SdPins,
    cam_ok: bool,
    mic_ok: bool,
    ring: Ring,
    /// Frames pinned by `CamMark`, newest last.
    marks: VecDeque<(u32, Shot)>,
    /// WiFi is brought up on first use: initialised at boot it holds ~40 KB of internal RAM for nothing.
    wifi: Option<BlockingWifi<EspWifi<'static>>>,
    modem: Option<Modem<'static>>,
    sysloop: EspSystemEventLoop,
    nvs: EspDefaultNvsPartition,
    /// The I2S speaker shared with the standalone engine: the app's replies play here in Mode A.
    speaker: Option<engine::Speaker>,
}

fn main() -> anyhow::Result<()> {
    sys::link_patches();
    let p = Peripherals::take()?;
    let sysloop = EspSystemEventLoop::take()?;
    let nvs = EspDefaultNvsPartition::take()?;
    // Settings used to arrive as a whole .env from the laptop; now they are built from pairing.
    let _ = esp_idf_svc::nvs::EspNvs::new(nvs.clone(), engine::NVS_NS, true).map(|n| n.remove("env"));

    let uart = UartDriver::new(
        p.uart0,
        p.pins.gpio43,
        p.pins.gpio44,
        None::<AnyIOPin>,
        None::<AnyIOPin>,
        // 8 KB TX buffer (was 32 KB for video streaming): writes just wait a bit longer, RAM is scarcer.
        &UartConfig::new().baudrate(Hertz(BAUD)).rx_fifo_size(4096).tx_fifo_size(8 * 1024),
    )?;
    let (utx, urx) = uart.into_split();
    let tx: Tx = Arc::new(Link { uart: Mutex::new(utx), tcp: Mutex::new(None) });
    send(&tx, &Response::Log(format!("{FW_VERSION} boot")));
    // The text console is off: without this a panic reboots the board with no trace.
    let ptx = tx.clone();
    std::panic::set_hook(Box::new(move |i| send(&ptx, &Response::Log(format!("PANIC: {i}")))));
    net::capture_idf_log();
    // Anything after the UART is up reports its failure there; a bare `?` used to end main silently
    // and leave the board alive but deaf.
    let r = (|| -> anyhow::Result<()> {
        let cam_ok = match camera::init(if engine::paired(&nvs) { camera::Mode::Photo } else { camera::Mode::Scan }) {
            Ok(()) => true,
            Err(e) => {
                send(&tx, &Response::Log(format!("kamera gagal init: {e}")));
                false
            }
        };
        let temp = TempSensorDriver::new(&TempSensorConfig::default(), p.temp_sensor)
            .and_then(|mut t| t.enable().map(|_| t))
            .ok();

        let ring: Ring = Arc::default();
        if cam_ok {
            spawn_camera(&ring)?;
        }
        // Bring BLE up here, on the internal-RAM main stack: NimBLE's first init reads NVS (flash), which
        // crashed the board in a boot loop when the beacon thread (PSRAM stack) did it.
        let _ = BLEDevice::take();
        if let Err(e) = phone::init() {
            send(&tx, &Response::Log(format!("jembatan HP gagal: {e}")));
        }
        led::set(if engine::paired(&nvs) { led::Led::On } else { led::Led::Pairing });
        led::spawn(tx.clone(), p.pins.gpio48)?;
        // Threads that never touch flash get PSRAM stacks: internal RAM is the scarce part (WiFi, BLE, TLS).
        psram_stacks(true)?;
        let mic_ok = spawn_mic(&tx, p.i2s0, p.pins.gpio41, p.pins.gpio14, p.pins.gpio42)?;
        // Speaker amp (MAX98357A) on I2S1: BCLK 21, LRC 47, DIN 2. Without it fitted, writes just go nowhere.
        // auto_clear: a starved TX DMA repeats its last buffer by default, so a reply whose SayEnd never
        // arrives (link drop, passive flip, TTS error) would loop its last ~60 ms; with it, DMA idles silent.
        let speaker_cfg = StdConfig::new(
            I2sConfig::default().auto_clear(true),
            StdClkConfig::from_sample_rate_hz(24_000),
            StdSlotConfig::philips_slot_default(DataBitWidth::Bits16, SlotMode::Stereo),
            StdGpioConfig::default(),
        );
        let speaker = I2sDriver::<I2sTx>::new_std_tx(
            p.i2s1,
            &speaker_cfg,
            p.pins.gpio21,
            p.pins.gpio2,
            None::<AnyIOPin>,
            p.pins.gpio47,
        )
        .and_then(|mut d| d.tx_enable().map(|_| d));
        let speaker = match speaker {
            Ok(d) => Some(Arc::new(Mutex::new(d))),
            Err(e) => {
                send(&tx, &Response::Log(format!("speaker I2S gagal init: {e}")));
                None
            }
        };

        // BOOT button (GPIO0, active low) = wake without the wake word. Polled: 20 ms latency is fine for
        // a thumb, and a level must hold for two polls before it is reported, which debounces the contact.
        match PinDriver::input(p.pins.gpio0, Pull::Up) {
            Ok(btn) => {
                let tx = tx.clone();
                std::thread::Builder::new().stack_size(4096).spawn(move || {
                    let (mut reported, mut last) = (false, false);
                    loop {
                        let now = btn.is_low();
                        if now == last && now != reported {
                            reported = now;
                            send(&tx, &Response::Button(now));
                        }
                        last = now;
                        std::thread::sleep(Duration::from_millis(20));
                    }
                })?;
            }
            Err(e) => send(&tx, &Response::Log(format!("tombol BOOT gagal init: {e}"))),
        }
        spawn_beacon()?;
        phone::spawn_parser()?;
        // The app's reply audio: drained by its own thread, so Ping/Mic/CamPhoto never wait behind I2S.
        {
            let (say_tx, say_rx) = std::sync::mpsc::sync_channel::<SayMsg>(64);
            let _ = SAY_Q.set(say_tx);
            let speaker = speaker.clone();
            let tx = tx.clone();
            std::thread::Builder::new().stack_size(6 * 1024).spawn(move || {
                // dev log: temporary until the speaker amp is fitted
                let (mut start, mut last, mut bytes, mut fails, mut logged) = (None, None, 0usize, 0u32, 0usize);
                for msg in say_rx {
                    match msg {
                        SayMsg::Pcm(pcm) => {
                            // dev log: temporary until the speaker amp is fitted
                            let now = Instant::now();
                            // A >2 s hole with no End means the previous clip's marker never arrived.
                            if start.is_none() || last.is_some_and(|t: Instant| now.duration_since(t) > Duration::from_secs(2)) {
                                let note = if start.is_some() { " (tanpa penanda selesai)" } else { "" };
                                send(&tx, &Response::Log(format!("speaker: audio jawaban masuk{note}")));
                                (start, bytes, fails, logged) = (Some(now), 0, 0, 0);
                            }
                            last = Some(now);
                            bytes += pcm.len();
                            if !engine::say(speaker.as_ref(), &pcm) {
                                fails += 1;
                            }
                            if bytes - logged >= 48_000 {
                                logged = bytes;
                                send(&tx, &Response::Log(format!("speaker: {:.1} s audio, {bytes} B, gagal {fails}", bytes as f32 / 48_000.0)));
                            }
                        }
                        SayMsg::End => {
                            engine::say_end(speaker.as_ref());
                            // dev log: temporary until the speaker amp is fitted
                            if let Some(t) = start {
                                let (audio_s, wall_s) = (bytes as f32 / 48_000.0, t.elapsed().as_secs_f32());
                                send(&tx, &Response::Log(format!("speaker: selesai {audio_s:.1} s audio, {bytes} B, gagal {fails}, {wall_s:.1} s")));
                            }
                            (start, last, bytes, fails, logged) = (None, None, 0, 0, 0);
                        }
                    }
                }
            })?;
        }
        // Laptop -> glasses -> phone tool calls, answered asynchronously so the request loop never waits.
        let (q_tx, q_rx) = std::sync::mpsc::sync_channel::<(u32, String, String)>(4);
        let _ = PHONE_Q.set(q_tx);
        {
            let tx = tx.clone();
            std::thread::Builder::new().stack_size(6 * 1024).spawn(move || {
                for (id, name, args) in q_rx {
                    let args = serde_json::from_str(&args).unwrap_or(serde_json::Value::Null);
                    let (ok, text) = match phone::call(&name, &args, Duration::from_secs(20)) {
                        Ok(t) => (true, t),
                        Err(e) => (false, e),
                    };
                    send(&tx, &Response::ExtraResult { id, ok, text });
                }
            })?;
        }
        psram_stacks(false)?;

        let board = Board {
            tx: tx.clone(),
            temp,
            sd: SdPins { slot: p.sdmmc1, cmd: p.pins.gpio38, clk: p.pins.gpio39, d0: p.pins.gpio40 },
            cam_ok,
            mic_ok,
            ring,
            marks: VecDeque::new(),
            wifi: None,
            modem: Some(p.modem),
            sysloop,
            nvs,
            speaker: speaker.clone(),
        };
        send(&tx, &Response::Info(board.info()));
        let board = Arc::new(Mutex::new(board));
        let nvs_engine = board.lock().unwrap().nvs.clone();
        engine::spawn(board.clone(), tx.clone(), nvs_engine, speaker)?;

        let mut deframer = Deframer::default();
        let mut buf = [0u8; 512];
        let timeout = TickType::from(Duration::from_millis(20)).ticks();
        // The app over WiFi is served from this same loop (no extra thread: internal RAM is tight).
        let mut listener: Option<std::net::TcpListener> = None;
        let mut client: Option<(Arc<std::net::TcpStream>, Deframer)> = None;
        loop {
            let n = urx.read(&mut buf, timeout).unwrap_or(0);
            if n > 0 {
                let mut reqs = vec![];
                deframer.push::<Request>(&buf[..n], |r| reqs.push(r));
                for r in reqs {
                    serve(&board, &tx, r);
                }
            }
            if listener.is_none() && IP.lock().unwrap().is_some() {
                listener = std::net::TcpListener::bind(("0.0.0.0", TCP_PORT)).ok().filter(|l| l.set_nonblocking(true).is_ok());
            }
            if let Some(Ok((s, _))) = listener.as_ref().map(|l| l.accept()) {
                // Blocking socket with short read timeout: writes (photos) must not hit WouldBlock.
                let _ = s.set_nonblocking(false);
                let _ = s.set_read_timeout(Some(Duration::from_millis(5)));
                let _ = s.set_write_timeout(Some(Duration::from_secs(2)));
                let _ = s.set_nodelay(true);
                let s = Arc::new(s);
                *tx.tcp.lock().unwrap() = Some(s.clone()); // a new app connection replaces the old one
                client = Some((s, Deframer::default()));
                send(&tx, &Response::Log("app tersambung lewat WiFi".into()));
            }
            if let Some((s, d)) = client.as_mut() {
                use std::io::Read;
                match (&**s).read(&mut buf) {
                    Ok(0) => client = None,
                    Ok(n) => {
                        let mut reqs = vec![];
                        d.push::<Request>(&buf[..n], |r| reqs.push(r));
                        for r in reqs {
                            serve(&board, &tx, r);
                        }
                    }
                    Err(e) if matches!(e.kind(), std::io::ErrorKind::WouldBlock | std::io::ErrorKind::TimedOut) => {}
                    Err(_) => client = None,
                }
                if client.is_none() {
                    *tx.tcp.lock().unwrap() = None;
                }
            }
        }
    })();
    if let Err(e) = r {
        loop {
            send(&tx, &Response::Log(format!("init gagal: {e:?}")));
            std::thread::sleep(Duration::from_secs(2));
        }
    }
    Ok(())
}

/// Camera thread (core 1): while watching, keeps every UXGA frame in the ring; otherwise the sensor sleeps.
fn spawn_camera(ring: &Ring) -> anyhow::Result<()> {
    // Stack in PSRAM: internal RAM is tight, and this thread never touches flash (which PSRAM stacks must avoid).
    ThreadSpawnConfiguration {
        pin_to_core: Some(Core::Core1),
        priority: 1,
        stack_size: 8 * 1024,
        stack_alloc_caps: MallocCap::Spiram | MallocCap::Cap8bit, // never touches flash
        ..Default::default()
    }
    .set()?;
    let ring = ring.clone();
    std::thread::Builder::new().stack_size(8 * 1024).spawn(move || {
        // Sensor is in software standby whenever nobody watches (saves battery); only this thread
        // switches it, so the power state can't race with a capture.
        let mut woke_at: Option<i64> = None;
        // The first frames after waking are dark / striped while exposure settles.
        let mut settle = 0u8;
        loop {
            if !WATCH.load(Ordering::Relaxed) {
                if woke_at.take().is_some() {
                    camera::standby(true);
                    ring.lock().unwrap().clear(); // asleep: those frames are stale anyway
                }
                std::thread::sleep(Duration::from_millis(10));
                continue;
            }
            if woke_at.is_none() {
                camera::standby(false);
                woke_at = Some(now_us());
                settle = 2;
            }
            let Some(f) = camera::capture() else { continue };
            // The driver may still hold a frame from before standby: never keep that as "now".
            if f.timestamp_us() < woke_at.unwrap_or(0) {
                continue;
            }
            if settle > 0 {
                settle -= 1;
                continue;
            }
            let shot = Shot { ts: f.timestamp_us(), w: f.width(), h: f.height(), jpeg: Arc::new(f.data().to_vec()) };
            drop(f);
            let now = now_us();
            let mut r = ring.lock().unwrap();
            r.push_back(shot.clone());
            while r.front().is_some_and(|s| now - s.ts > RING_US) || r.iter().map(|s| s.jpeg.len()).sum::<usize>() > RING_BYTES {
                r.pop_front();
            }
            drop(r);
        }
    })?;
    ThreadSpawnConfiguration::default().set()?;
    Ok(())
}

/// INMP441 (L/R=GND -> left slot): 24-bit samples MSB-aligned in 32-bit Philips slots. Returns false
/// (and logs) if the I2S driver can't start.
fn spawn_mic(
    tx: &Tx,
    i2s: esp_idf_svc::hal::i2s::I2S0<'static>,
    sck: esp_idf_svc::hal::gpio::Gpio41<'static>,
    sd: esp_idf_svc::hal::gpio::Gpio14<'static>,
    ws: esp_idf_svc::hal::gpio::Gpio42<'static>,
) -> anyhow::Result<bool> {
    let mic = I2sDriver::new_std_rx(i2s, &StdConfig::philips(MIC_RATE, DataBitWidth::Bits32), sck, sd, None::<AnyIOPin>, ws)
        .and_then(|mut d| d.rx_enable().map(|_| d));
    let mut mic = match mic {
        Ok(m) => m,
        Err(e) => {
            send(tx, &Response::Log(format!("mic I2S gagal init: {e}")));
            return Ok(false);
        }
    };
    // Reader never touches the UART: a photo can hold the UART lock for ~0.7 s, longer than the I2S DMA
    // buffer, so chunks queue here (~1 s) and a sender thread drains them.
    let (q_tx, q_rx) = std::sync::mpsc::sync_channel::<Vec<u8>>(64);
    let tx = tx.clone();
    std::thread::Builder::new().stack_size(4096).spawn(move || {
        for pcm in q_rx {
            send(&tx, &Response::Audio(pcm));
        }
    })?;
    std::thread::Builder::new().stack_size(8 * 1024).spawn(move || {
        // Read continuously so a Mic(true) starts with fresh audio, not a stale DMA backlog.
        let mut raw = vec![0u8; 512 * 4];
        let timeout = TickType::from(Duration::from_millis(100)).ticks();
        let (mut x1, mut y1) = (0f32, 0f32); // DC blocker state: the INMP441 output drifts by thousands of LSB
        loop {
            let n = mic.read(&mut raw, timeout).unwrap_or(0);
            let (to_app, to_engine) = (MIC.load(Ordering::Relaxed), engine::LISTEN.load(Ordering::Relaxed));
            if n == 0 || !(to_app || to_engine) {
                continue;
            }
            let pcm: Vec<u8> = raw[..n]
                // Mono mode still delivers both slots (L,R,L,R…) on this IDF; R is always 0, keep L.
                .chunks_exact(8)
                .flat_map(|c| {
                    let x = (i32::from_le_bytes([c[0], c[1], c[2], c[3]]) >> 14) as f32; // 24-bit -> i16 scale, 4x gain
                    y1 = x - x1 + 0.995 * y1; // one-pole high-pass, ~13 Hz at 16 kHz
                    x1 = x;
                    (y1.clamp(i16::MIN as f32, i16::MAX as f32) as i16).to_le_bytes()
                })
                .collect();
            if to_engine {
                if let Some(e) = engine::MIC.get() {
                    let _ = e.try_send(pcm.chunks_exact(2).map(|c| i16::from_le_bytes([c[0], c[1]])).collect());
                }
            }
            if to_app {
                let _ = q_tx.try_send(pcm); // queue full = link stalled > 1 s; drop rather than block the I2S read
            }
        }
    })?;
    Ok(true)
}

impl Board {
    fn handle(&mut self, req: Request) -> Response {
        if !engine::paired(&self.nvs) && !matches!(req, Request::Ping(_) | Request::GetInfo) {
            return Response::Error("kacamata belum dipasangkan".into());
        }
        match req {
            Request::Ping(n) => Response::Pong(n),
            Request::GetInfo => Response::Info(self.info()),
            Request::Mic(_) if !self.mic_ok => Response::Error("mic I2S tidak aktif".into()),
            Request::Mic(on) => {
                MIC.store(on, Ordering::Relaxed);
                Response::Ok
            }
            Request::CamMirror(_) | Request::CamWatch(_) | Request::CamMark { .. } | Request::CamPhoto { .. } if !self.cam_ok => {
                Response::Error("kamera tidak terdeteksi".into())
            }
            Request::CamMirror(on) => {
                if camera::set_mirror(on) {
                    Response::Ok
                } else {
                    Response::Error("sensor menolak mirror".into())
                }
            }
            Request::CamWatch(on) => {
                WATCH.store(on, Ordering::Relaxed);
                Response::Ok
            }
            Request::CamMark { id, ago_ms } => {
                if self.mark(id, ago_ms) {
                    Response::Ok
                } else {
                    Response::Log(format!("foto #{id}: tidak ada frame dari saat itu (kamera tidur?)"))
                }
            }
            Request::CamPhoto { id, save } => self.cam_photo(id, save),
            Request::WifiScan => match self.wifi() {
                Ok(w) => match w.scan() {
                    Ok(aps) => Response::WifiScan(
                        aps.into_iter()
                            .map(|a| WifiAp {
                                ssid: a.ssid.as_str().into(),
                                bssid: a.bssid,
                                rssi: a.signal_strength,
                                channel: a.channel,
                                auth: a.auth_method.map_or("?".into(), |m| format!("{m:?}")),
                            })
                            .collect(),
                    ),
                    Err(e) => Response::Error(format!("wifi scan: {e}")),
                },
                Err(e) => Response::Error(format!("wifi: {e}")),
            },
            Request::WifiConnect { ssid, password } => {
                send(&self.tx, &Response::Wifi(WifiStatus::Connecting));
                Response::Wifi(self.wifi_connect(&ssid, &password))
            }
            Request::WifiDisconnect => {
                if let Some(w) = &mut self.wifi {
                    let _ = w.disconnect();
                }
                Response::Wifi(WifiStatus::Disconnected)
            }
            Request::BleScan { seconds } => ble_scan(seconds),
            Request::BleAdvertise(on) => {
                BEACON.store(on, Ordering::Relaxed);
                Response::BleAdvertising(on)
            }
            Request::ExtraTools => Response::ExtraTools(serde_json::Value::Array(phone::tools()).to_string()),
            Request::ExtraCall { id, name, args } => match PHONE_Q.get().map(|q| q.try_send((id, name, args))) {
                Some(Ok(())) => Response::Ok,
                _ => Response::ExtraResult { id, ok: false, text: "antrean HP penuh".into() },
            },
            Request::SetVoiceprint(json) => match engine::save_voiceprint(&self.nvs, &json) {
                Ok(()) => Response::Ok,
                Err(e) => Response::Error(e),
            },
            Request::Say(pcm) => {
                if self.speaker.is_none() {
                    return Response::Error("speaker I2S tidak aktif".into());
                }
                // Drop when the queue is full (the board is already seconds behind): never block the loop.
                if let Some(q) = SAY_Q.get() {
                    let _ = q.try_send(SayMsg::Pcm(pcm));
                }
                Response::Ok
            }
            Request::SayEnd => {
                if self.speaker.is_none() {
                    return Response::Error("speaker I2S tidak aktif".into());
                }
                // Best effort: auto_clear already silences a starved DMA, so a dropped marker is harmless.
                if let Some(q) = SAY_Q.get() {
                    let _ = q.try_send(SayMsg::End);
                }
                Response::Ok
            }
        }
    }

    /// Pins the kept frame closest to `ago_ms` before now under `id`, for a later `CamPhoto`.
    fn mark(&mut self, id: u32, ago_ms: u32) -> bool {
        let t = now_us() - ago_ms as i64 * 1000;
        let best = self.ring.lock().unwrap().iter().min_by_key(|s| (s.ts - t).abs()).filter(|s| (s.ts - t).abs() < 1_500_000).cloned();
        let Some(shot) = best else { return false };
        self.marks.push_back((id, shot));
        while self.marks.len() > 4 {
            self.marks.pop_front();
        }
        true
    }

    fn info(&self) -> DeviceInfo {
        unsafe {
            DeviceInfo {
                chip: "ESP32-S3".into(),
                fw_version: FW_VERSION.into(),
                uptime_ms: (now_us() / 1000) as u64,
                reset_reason: reset_reason(),
                camera_sensor: if self.cam_ok { camera::sensor_name() } else { None },
                temp_c: self.temp.as_ref().and_then(|t| t.get_celsius().ok()),
                heap_free: sys::heap_caps_get_free_size(sys::MALLOC_CAP_INTERNAL) as u32,
                heap_min_free: sys::heap_caps_get_minimum_free_size(sys::MALLOC_CAP_INTERNAL) as u32,
                psram_free: sys::heap_caps_get_free_size(sys::MALLOC_CAP_SPIRAM) as u32,
                assistant: engine::STATUS.lock().map(|s| s.clone()).unwrap_or_default(),
                ip: (*IP.lock().unwrap()).map(|ip| std::net::Ipv4Addr::from(ip).to_string()),
                phone: phone::device(),
                location: phone::location_cached(),
                paired: engine::paired(&self.nvs),
                ble_mac: {
                    let mut m = [0u8; 6];
                    sys::esp_read_mac(m.as_mut_ptr(), sys::esp_mac_type_t_ESP_MAC_BT);
                    m.iter().map(|b| format!("{b:02X}")).collect::<Vec<_>>().join(":")
                },
            }
        }
    }

    fn wifi(&mut self) -> anyhow::Result<&mut BlockingWifi<EspWifi<'static>>> {
        if self.wifi.is_none() {
            let modem = self.modem.take().ok_or_else(|| anyhow::anyhow!("modem sudah dipakai"))?;
            let mut w = BlockingWifi::wrap(EspWifi::new(modem, self.sysloop.clone(), Some(self.nvs.clone()))?, self.sysloop.clone())?;
            w.set_configuration(&Configuration::Client(ClientConfiguration::default()))?;
            // Disconnect reason codes (201 no AP found, 15 4-way handshake timeout, 2 auth expired, ...) for
            // association failures; subscribed once, kept for the life of the WiFi driver.
            std::mem::forget(self.sysloop.subscribe::<esp_idf_svc::wifi::WifiEvent, _>(|e| {
                if let esp_idf_svc::wifi::WifiEvent::StaDisconnected(d) = e {
                    let mut r = WIFI_REASONS.lock().unwrap();
                    if r.len() < 8 {
                        r.push(d.reason());
                    }
                }
            })?);
            w.start()?;
            self.wifi = Some(w);
        }
        Ok(self.wifi.as_mut().unwrap())
    }

    fn wifi_connect(&mut self, ssid: &str, password: &str) -> WifiStatus {
        let wifi = match self.wifi() {
            Ok(w) => w,
            Err(e) => return WifiStatus::Failed(e.to_string()),
        };
        let _ = wifi.disconnect();
        WIFI_REASONS.lock().unwrap().clear();
        let why = || format!("[alasan putus WiFi: {:?}] {}", WIFI_REASONS.lock().unwrap(), net::diag());
        let (Ok(ssid_h), Ok(pass_h)) = (ssid.try_into(), password.try_into()) else {
            return WifiStatus::Failed("SSID maks 32 karakter, password maks 64".into());
        };
        let conf = ClientConfiguration {
            ssid: ssid_h,
            password: pass_h,
            auth_method: if password.is_empty() { AuthMethod::None } else { AuthMethod::WPA2Personal },
            ..Default::default()
        };
        if let Err(e) = wifi.set_configuration(&Configuration::Client(conf)) {
            return WifiStatus::Failed(e.to_string());
        }
        if let Err(e) = wifi.connect() {
            return WifiStatus::Failed(format!("gagal asosiasi (password salah / sinyal lemah?): {e} {}", why()));
        }
        if let Err(e) = wifi.wait_netif_up() {
            return WifiStatus::Failed(format!("tidak dapat IP (DHCP): {e} {}", why()));
        }
        let ip = wifi.wifi().sta_netif().get_ip_info();
        let mut ap: sys::wifi_ap_record_t = unsafe { core::mem::zeroed() };
        let rssi = if unsafe { sys::esp_wifi_sta_get_ap_info(&mut ap) } == 0 { ap.rssi } else { 0 };
        match ip {
            Ok(i) => WifiStatus::Connected { ip: i.ip.to_string(), gateway: i.subnet.gateway.to_string(), rssi },
            Err(e) => WifiStatus::Failed(e.to_string()),
        }
    }

    fn cam_photo(&mut self, id: u32, save: Option<String>) -> Response {
        let Some((_, shot)) = self.marks.iter().find(|(m, _)| *m == id).cloned() else {
            return Response::Photo { id, width: 0, height: 0, jpeg: vec![], saved: None };
        };
        let saved = save.map(|name| {
            // Only a plain file name: it comes over the wire and must not escape /sdcard/DCIM.
            let name: String = name.chars().filter(|c| c.is_ascii_alphanumeric() || "_-.".contains(*c)).collect();
            self.with_sd(|| {
                std::fs::create_dir_all("/sdcard/DCIM")?;
                let path = format!("/sdcard/DCIM/{name}");
                std::fs::write(&path, shot.jpeg.as_slice())?;
                Ok(path)
            })
            .map_err(|e| e.to_string())
        });
        Response::Photo { id, width: shot.w, height: shot.h, jpeg: shot.jpeg.to_vec(), saved }
    }

    /// Mounts the SD card at /sdcard for `f` and unmounts it afterwards.
    fn with_sd<T>(&mut self, f: impl FnOnce() -> anyhow::Result<T>) -> anyhow::Result<T> {
        // Freenove ESP32-S3 CAM SD slot: 1-bit SDMMC, CMD=38 CLK=39 D0=40.
        let s = &mut self.sd;
        // SAFETY: each reborrowed driver is dropped before this function returns, so the pins are free again.
        let host = unsafe {
            SdMmcHostDriver::new_1bit(
                s.slot.reborrow(),
                s.cmd.reborrow(),
                s.clk.reborrow(),
                s.d0.reborrow(),
                None::<AnyIOPin>,
                None::<AnyIOPin>,
                &SdMmcHostConfiguration::new(),
            )?
        };
        let card = SdCardDriver::new_mmc(host, &SdCardConfiguration::new()).map_err(|e| anyhow::anyhow!("kartu tidak terdeteksi ({e})"))?;
        let mounted = esp_idf_svc::io::vfs::MountedFatfs::mount(esp_idf_svc::fs::fatfs::Fatfs::new_sdcard(0, card)?, "/sdcard", 4)
            .map_err(|e| anyhow::anyhow!("mount FAT gagal, kartu belum diformat FAT32? ({e})"))?;
        let r = f();
        drop(mounted);
        r
    }
}

fn ble_scan(seconds: u8) -> Response {
    let dev = BLEDevice::take();
    let mut found: BTreeMap<String, BleDevice> = BTreeMap::new();
    let mut scan = BLEScan::new();
    scan.active_scan(true).interval(100).window(99);
    let res = block_on(scan.start(dev, seconds.clamp(1, 15) as i32 * 1000, |d, data| {
        let addr = d.addr().to_string();
        let name = data.name().map(|n| String::from_utf8_lossy(n).into_owned());
        let e = found.entry(addr.clone()).or_insert(BleDevice { addr, name: None, rssi: d.rssi() });
        e.rssi = d.rssi();
        if name.is_some() {
            e.name = name;
        }
        None::<()>
    }));
    match res {
        Ok(_) => Response::BleScan(found.into_values().collect()),
        Err(e) => Response::Error(format!("BLE scan: {e:?}")),
    }
}

/// WiFi address once connected (set by the engine), advertised in the beacon and reported in `Info`.
static IP: Mutex<Option<[u8; 4]>> = Mutex::new(None);
/// WiFi disconnect reason codes since the last `wifi_connect`.
static WIFI_REASONS: Mutex<Vec<u16>> = Mutex::new(Vec::new());
/// Presence beacon on (default). Off on request, and while pairing joins WiFi (the BLE link starves it).
pub static BEACON: AtomicBool = AtomicBool::new(true);

/// Presence beacon: the app judges "near the computer" by how well it hears this (RSSI), and finds the
/// glasses' IP in it to connect over WiFi. The payload changes every second (counter) because BlueZ only
/// reports advertisements that differ from the last one.
fn spawn_beacon() -> anyhow::Result<()> {
    std::thread::Builder::new().stack_size(6 * 1024).spawn(|| {
        let dev = BLEDevice::take();
        let mut n = 0u8;
        let mut on = false;
        loop {
            let want = BEACON.load(Ordering::Relaxed);
            let mut adv = dev.get_advertising().lock();
            if want {
                n = n.wrapping_add(1);
                let ip = IP.lock().unwrap().unwrap_or([0; 4]);
                let mfg = [0xFF, 0xFF, BEACON_TAG, n, ip[0], ip[1], ip[2], ip[3]];
                let _ = adv.set_data(BLEAdvertisementData::new().name("Sora").manufacturer_data(&mfg));
                // Also restarts it after a phone connects (NimBLE stops advertising on a connection), so the
                // laptop keeps hearing the glasses. 100-200 ms: several fresh packets a second.
                if !on || !adv.is_advertising() {
                    adv.min_interval(160).max_interval(320);
                    on = adv.start().is_ok();
                }
            } else if on {
                let _ = adv.stop();
                on = false;
            }
            drop(adv);
            std::thread::sleep(Duration::from_secs(1));
        }
    })?;
    Ok(())
}

/// Stacks of threads spawned from now on go to PSRAM (on) or back to the default internal RAM (off).
/// Only for threads that never write flash (NVS): flash writes pause the cache that PSRAM sits behind.
fn psram_stacks(on: bool) -> anyhow::Result<()> {
    let mut c = ThreadSpawnConfiguration::default();
    if on {
        c.stack_alloc_caps = MallocCap::Spiram | MallocCap::Cap8bit;
    }
    c.set()?;
    Ok(())
}

fn reset_reason() -> String {
    use sys::*;
    #[allow(non_upper_case_globals)]
    match unsafe { esp_reset_reason() } {
        esp_reset_reason_t_ESP_RST_POWERON => "power on",
        esp_reset_reason_t_ESP_RST_EXT => "pin reset",
        esp_reset_reason_t_ESP_RST_SW => "software restart",
        esp_reset_reason_t_ESP_RST_PANIC => "panic / crash",
        esp_reset_reason_t_ESP_RST_INT_WDT => "interrupt watchdog",
        esp_reset_reason_t_ESP_RST_TASK_WDT => "task watchdog",
        esp_reset_reason_t_ESP_RST_WDT => "watchdog",
        esp_reset_reason_t_ESP_RST_BROWNOUT => "brownout (tegangan drop)",
        esp_reset_reason_t_ESP_RST_USB => "USB",
        _ => "lainnya",
    }
    .into()
}
