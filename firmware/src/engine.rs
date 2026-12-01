//! Standalone Sora: when no companion app has talked to the board for a few seconds, the glasses run
//! the assistant themselves — WiFi, VAD, wake word and commands via cloud STT, the `sora-core` agent, and
//! spoken replies on the I2S speaker. With the app connected, the app is the brain and this just waits.
use crate::net::EspHttp;
use crate::{now_us, send, Board, Tx, WATCH};

pub fn now_ms() -> u32 {
    (now_us() / 1000) as u32
}
use esp_idf_svc::hal::delay::TickType;
use esp_idf_svc::hal::i2s::{I2sDriver, I2sTx};
use esp_idf_svc::nvs::{EspDefaultNvsPartition, EspNvs, NvsDefault};
use esp_idf_svc::sntp::EspSntp;
use protocol::{Response, WifiStatus};
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::mpsc::{sync_channel, Receiver, SyncSender};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::{Duration, Instant};
use sora_core::agent::{hear_command, hear_wake, Heard};
use sora_core::vad::{Utterance, Vad};
use sora_core::{speech, Agent, Event, Host, Photo, Stt};

/// Last time a companion app sent anything (ms since boot; Xtensa has no 64-bit atomics, wrapping
/// compare is fine for 49 days). The app polls every 2 s; right after boot it gets 5 s to show up.
pub static HOST_SEEN_MS: AtomicU32 = AtomicU32::new(0);
const HOST_TIMEOUT_MS: u32 = 5_000;
/// The engine wants mic audio (the mic thread tees it here, independent of the app's `Mic` flag).
pub static LISTEN: AtomicBool = AtomicBool::new(false);
pub static MIC: OnceLock<SyncSender<Vec<i16>>> = OnceLock::new();
/// Shown in `DeviceInfo::assistant`.
pub static STATUS: Mutex<String> = Mutex::new(String::new());

pub const NVS_NS: &str = "sora";
const LISTEN_FOR: Duration = Duration::from_secs(8);
const FOLLOW_UP_FOR: Duration = Duration::from_secs(20);
const CAM_IDLE: Duration = Duration::from_secs(5);
/// How often idle, online glasses ask the server whether they are still paired.
const ME_EVERY: Duration = Duration::from_secs(300);

fn set_status(s: impl Into<String>) {
    *STATUS.lock().unwrap() = s.into();
}

pub fn host_alive() -> bool {
    now_ms().wrapping_sub(HOST_SEEN_MS.load(Ordering::Relaxed)) < HOST_TIMEOUT_MS
}

/// True when pairing stored a device token.
pub fn paired(nvs: &EspDefaultNvsPartition) -> bool {
    EspNvs::new(nvs.clone(), NVS_NS, false).is_ok_and(|n| n.str_len("dev_token").is_ok_and(|l| l.is_some()))
}

/// Stores the owner's voiceprint sent by the app (empty = forget it).
pub fn save_voiceprint(nvs: &EspDefaultNvsPartition, json: &str) -> Result<(), String> {
    let mut n = EspNvs::new(nvs.clone(), NVS_NS, true).map_err(|e| e.to_string())?;
    if json.is_empty() {
        return n.remove("vp").map(|_| ()).map_err(|e| format!("NVS: {e}"));
    }
    sora_core::voice::Voiceprint::from_json(json).ok_or("voiceprint rusak")?;
    n.set_str("vp", json).map_err(|e| format!("NVS: {e}"))
}

fn nvs_str(nvs: &EspDefaultNvsPartition, key: &str) -> Option<String> {
    let mut buf = vec![0u8; 1024];
    EspNvs::new(nvs.clone(), NVS_NS, false).ok()?.get_str(key, &mut buf).ok().flatten().map(String::from)
}

fn env_var<'a>(env: &'a str, key: &str) -> Option<&'a str> {
    env.lines().filter_map(|l| l.split_once('=')).find(|(k, _)| k.trim() == key).map(|(_, v)| v.trim().trim_matches('"'))
}

/// The speaker (MAX98357A on I2S1): 24 kHz mono from the TTS model, written to both slots.
pub type Speaker = Arc<Mutex<I2sDriver<'static, I2sTx>>>;

struct I2sOut(Option<Speaker>);

struct I2sSink(Speaker);

impl sora_core::Speaker for I2sOut {
    fn open(&self) -> Result<Box<dyn sora_core::Sink>, String> {
        self.0.clone().map(|s| Box::new(I2sSink(s)) as Box<dyn sora_core::Sink>).ok_or_else(|| "speaker I2S tidak aktif".into())
    }
}

impl sora_core::Sink for I2sSink {
    fn write(&mut self, pcm: &[u8]) -> bool {
        let stereo: Vec<u8> = pcm.chunks_exact(2).flat_map(|s| [s[0], s[1], s[0], s[1]]).collect();
        let t = TickType::from(Duration::from_millis(500)).ticks();
        self.0.lock().unwrap().write_all(&stereo, t).is_ok()
    }

    fn finish(self: Box<Self>, _cancel: &dyn Fn() -> bool) {
        // Push silence so the DMA ring plays out the tail instead of looping the last buffer.
        let silence = vec![0u8; 24_000 / 10 * 4];
        let t = TickType::from(Duration::from_millis(500)).ticks();
        let _ = self.0.lock().unwrap().write_all(&silence, t);
    }
}

/// Reply audio from the app (`Request::Say`): same 24 kHz mono PCM as the standalone TTS, played now.
pub fn say(speaker: Option<&Speaker>, pcm: &[u8]) -> bool {
    let Some(s) = speaker else { return false };
    sora_core::Sink::write(&mut I2sSink(s.clone()), pcm)
}

/// `Request::SayEnd`: a little silence so the DMA ring plays out the tail instead of looping it.
pub fn say_end(speaker: Option<&Speaker>) -> bool {
    say(speaker, &[0u8; 24_000 / 20 * 2]) // 50 ms mono; I2sSink duplicates it to both slots
}

/// Two rising beeps when the wake word is recognised.
fn chime(out: &I2sOut) {
    let Ok(mut s) = sora_core::Speaker::open(out) else { return };
    let tone = |hz: f32, ms: usize| {
        let n = 24 * ms;
        (0..n).flat_map(move |i| {
            let fade = (i.min(n - i) as f32 / 240.0).min(1.0);
            (((i as f32 * hz * std::f32::consts::TAU / 24_000.0).sin() * 9000.0 * fade) as i16).to_le_bytes()
        })
    };
    let pcm: Vec<u8> = tone(880.0, 90).chain(tone(1320.0, 120)).collect();
    s.write(&pcm);
    s.finish(&|| false);
}

struct FwHost {
    board: Arc<Mutex<Board>>,
    tx: Tx,
    nvs: Mutex<EspNvs<NvsDefault>>,
    mark: Mutex<Option<u32>>,
    tz: (i32, String),
}

impl Host for FwHost {
    fn event(&self, e: Event) {
        // Nobody may be listening (that's the point of standalone); if an app reconnects it sees these.
        let s = match e {
            Event::Photo(j) => format!("foto {} KB", j.len() / 1024),
            Event::Usage { .. } | Event::ReplyPart(_) => return, // a part every 50 ms would flood the log
            e => format!("{e:?}"),
        };
        send(&self.tx, &Response::Log(format!("[sora] {s}")));
    }

    fn cancelled(&self) -> bool {
        false // shortcut: no barge-in on the glasses yet (needs AEC with the speaker right next to the mic)
    }

    fn photo(&self, save: Option<String>) -> Result<Photo, String> {
        let id = self.mark.lock().unwrap().ok_or("kamera sedang tidur saat kamu bicara, jadi tidak ada foto")?;
        match self.board.lock().unwrap().cam_photo(id, save) {
            Response::Photo { jpeg, saved, .. } => Ok((jpeg, saved)),
            _ => Err("foto gagal".into()),
        }
    }

    fn sysinfo(&self) -> String {
        let b = self.board.lock().unwrap();
        let i = b.info();
        format!(
            "perangkat: kacamata Fenan berjalan mandiri (tanpa HP/laptop) lewat WiFi, suhu chip {}, menyala {} menit, kamera {}, \
             kartu SD untuk menyimpan foto; pesan/telepon/musik butuh HP yang terhubung",
            i.temp_c.map_or("-".into(), |t| format!("{t:.0} °C")),
            i.uptime_ms / 60_000,
            i.camera_sensor.unwrap_or_else(|| "tidak terdeteksi".into()),
        )
    }

    fn now(&self) -> Option<(i64, i32, String)> {
        let t = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).ok()?.as_secs() as i64;
        (t > 1_700_000_000).then(|| (t, self.tz.0, self.tz.1.clone())) // before SNTP the clock starts at 1970
    }

    fn load(&self, key: &str) -> Option<String> {
        let mut buf = vec![0u8; 4000];
        self.nvs.lock().unwrap().get_str(nvs_key(key), &mut buf).ok().flatten().map(String::from)
    }

    fn store(&self, key: &str, value: &str) -> Result<(), String> {
        self.nvs.lock().unwrap().set_str(nvs_key(key), value).map_err(|e| format!("NVS: {e}"))
    }

    fn extra_tools(&self) -> Vec<serde_json::Value> {
        crate::phone::tools()
    }

    fn run_extra(&self, name: &str, args: &serde_json::Value) -> Result<String, String> {
        crate::phone::call(name, args, Duration::from_secs(20))
    }

    fn location(&self) -> Option<(f64, f64)> {
        crate::phone::location()
    }

    fn location_cached(&self) -> Option<(f64, f64)> {
        crate::phone::location_cached()
    }
}

/// NVS keys are at most 15 characters.
fn nvs_key(k: &str) -> &str {
    &k[..k.len().min(15)]
}

#[derive(Clone, Copy, PartialEq)]
enum Listen {
    Idle,
    Awake(Instant),
}

pub fn spawn(board: Arc<Mutex<Board>>, tx: Tx, nvs: EspDefaultNvsPartition, speaker: Option<Speaker>) -> anyhow::Result<()> {
    let (mic_tx, mic_rx) = sync_channel::<Vec<i16>>(128);
    let _ = MIC.set(mic_tx);
    set_status("standby");
    // Internal-RAM stack: this thread writes NVS (flash), which a PSRAM stack must never do. TLS + JSON
    // need room; 24 KB measured enough for mbedTLS handshakes in ESP-IDF examples with margin.
    std::thread::Builder::new().stack_size(24 * 1024).spawn(move || run(board, tx, nvs, I2sOut(speaker), mic_rx))?;
    Ok(())
}

fn run(board: Arc<Mutex<Board>>, tx: Tx, nvs: EspDefaultNvsPartition, out: I2sOut, mic_rx: Receiver<Vec<i16>>) {
    let mut env = String::new();
    let mut agent: Option<Agent> = None;
    let mut host: Option<Arc<FwHost>> = None;
    let (mut wifi_ok, mut last_try): (bool, Option<Instant>) = (false, None);
    let mut sntp: Option<EspSntp<'static>> = None;
    let mut vad = Vad::default();
    let mut listen = Listen::Idle;
    let mut cam_until: Option<Instant> = None;
    let mut mark_id = 1_000_000u32; // apart from the app's ids
    let mut lan: Option<sora_core::claim::Lan> = None;
    let mut health = Instant::now();
    if !paired(&nvs) {
        set_status("belum dipasangkan: tunjukkan QR dari HP");
        crate::pairing::run_until_paired(&board, &nvs, &tx);
    }
    // Paired after a software restart = pairing just finished (the only other one, `forget`, boots unpaired).
    let mut greet = unsafe { esp_idf_svc::sys::esp_reset_reason() } == esp_idf_svc::sys::esp_reset_reason_t_ESP_RST_SW;
    let mut token = String::new();
    let mut me_at = Instant::now();
    loop {
        // Internal RAM over time: running out of it once broke every HTTPS upload (TLS "Failed to allocate").
        if health.elapsed() > Duration::from_secs(600) {
            health = Instant::now();
            use esp_idf_svc::sys::{heap_caps_get_free_size, heap_caps_get_minimum_free_size, MALLOC_CAP_INTERNAL};
            let (free, min) = unsafe { (heap_caps_get_free_size(MALLOC_CAP_INTERNAL), heap_caps_get_minimum_free_size(MALLOC_CAP_INTERNAL)) };
            send(&tx, &Response::Log(format!("[sora] RAM internal bebas {free} B (terendah {min} B)")));
        }
        // Settings.
        if agent.is_none() {
            let stored = match (nvs_str(&nvs, "wifi_ssid"), nvs_str(&nvs, "wifi_pass"), nvs_str(&nvs, "dev_token")) {
                (Some(ssid), Some(pass), Some(t)) => {
                    let env = sora_core::pairing::glasses_env(include_str!("../../app/native/hub/phone.env"), &ssid, &pass, &t);
                    token = t;
                    Some(env)
                }
                _ => None,
            };
            match stored.as_deref().map(sora_core::parse_config) {
                Some(Ok(cfg)) if matches!(cfg.stt, Stt::Api(_)) => {
                    env = stored.unwrap();
                    let tz = (env_var(&env, "TZ_OFFSET").and_then(|v| v.parse::<f32>().ok()).unwrap_or(7.0) * 3600.0) as i32;
                    let zone = env_var(&env, "TZ_NAME").unwrap_or("WIB").to_string();
                    let Ok(kv) = EspNvs::new(nvs.clone(), NVS_NS, true) else { continue };
                    host = Some(Arc::new(FwHost { board: board.clone(), tx: tx.clone(), nvs: Mutex::new(kv), mark: Mutex::new(None), tz: (tz, zone) }));
                    let mut a = Agent::new(cfg);
                    a.parallel = false; // one TLS session at a time on the glasses
                    agent = Some(a);
                }
                Some(Ok(_)) => set_status("belum siap: STT di kacamata harus lewat API (mis. GROQ), bukan LOCAL"),
                Some(Err(m)) => set_status(format!("belum dikonfigurasi: {}", m.join(", "))),
                None => set_status("data pairing tidak lengkap"),
            }
            if agent.is_none() {
                standby_if_host(&mic_rx);
                std::thread::sleep(Duration::from_secs(2));
                continue;
            }
        }
        let (Some(a), Some(h)) = (agent.as_mut(), host.clone()) else { continue };
        // WiFi is kept up in both modes: the app can then also reach the glasses over WiFi (no cable).
        if !wifi_ok {
            if last_try.is_some_and(|t| t.elapsed() < Duration::from_secs(20)) {
                standby_if_host(&mic_rx);
                std::thread::sleep(Duration::from_millis(500));
                continue;
            }
            last_try = Some(Instant::now());
            let (ssid, pass) = (env_var(&env, "WIFI_SSID").unwrap_or(""), env_var(&env, "WIFI_PASSWORD").unwrap_or(""));
            set_status(format!("menghubungkan WiFi {ssid}…"));
            match board.lock().unwrap().wifi_connect(ssid, pass) {
                WifiStatus::Connected { ip, .. } => {
                    wifi_ok = true;
                    sntp = sntp.or_else(|| EspSntp::new_default().ok());
                    if let Ok(addr) = ip.parse::<std::net::Ipv4Addr>() {
                        *crate::IP.lock().unwrap() = Some(addr.octets());
                    }
                    set_status(format!("siap (mandiri) via WiFi {ssid}, IP {ip}: ucapkan \"{}\"", a.cfg.wake));
                    if lan.is_none() {
                        lan = sora_core::claim::Lan::start("kacamata").map_err(|e| send(&tx, &Response::Log(format!("[sora] {e}")))).ok();
                    }
                    send(&tx, &Response::Log(format!("[sora] mandiri aktif via WiFi {ssid}")));
                    if std::mem::take(&mut greet) {
                        if let Some(e) = &a.cfg.tts {
                            speech::say(&EspHttp, &*h, &out, e, &a.cfg.voice, "Kacamata sudah tersambung");
                        }
                    }
                }
                other => {
                    set_status(format!("WiFi gagal ({other:?}), coba lagi 20 s"));
                    continue;
                }
            }
        }
        if me_at.elapsed() > ME_EVERY && listen == Listen::Idle && !vad.speaking() {
            me_at = Instant::now();
            match crate::pairing::check(&token) {
                Ok(s) if sora_core::pairing::unpaired(s) => {
                    send(&tx, &Response::Log("[sora] kacamata dilepas dari akun: hapus WiFi + token, mulai ulang".into()));
                    crate::pairing::forget(&nvs);
                }
                Ok(200) => {}
                Ok(s) => send(&tx, &Response::Log(format!("[sora] cek pairing: HTTP {s}"))),
                Err(e) => send(&tx, &Response::Log(format!("[sora] cek pairing: {e}"))),
            }
        }
        if standby_if_host(&mic_rx) {
            std::thread::sleep(Duration::from_millis(300));
            continue;
        }
        set_status(format!("mandiri via WiFi: ucapkan \"{}\"", a.cfg.wake));
        LISTEN.store(true, Ordering::Relaxed);
        if let Some(l) = &lan {
            l.tick();
        }
        let Ok(chunk) = mic_rx.recv_timeout(Duration::from_millis(200)) else {
            tick(&mut listen, &mut cam_until, &vad);
            continue;
        };
        let was = vad.speaking();
        let done = vad.push(&chunk);
        if !was && (vad.speaking() || !done.is_empty()) {
            WATCH.store(true, Ordering::Relaxed); // camera up while speaking, for the photo at its end
            cam_until = Some(Instant::now() + CAM_IDLE);
        }
        tick(&mut listen, &mut cam_until, &vad);
        for u in done {
            // The laptop or the phone may have heard it too: the nearest one answers.
            if let (Listen::Idle, Some(l)) = (listen, &lan) {
                let (score, end, at) = (sora_core::claim::clarity(&u.pcm, vad.noise()), sora_core::claim::ended_ms(u.tail_secs), Instant::now());
                if l.claim(score, end) {
                    std::thread::sleep(sora_core::claim::WINDOW);
                    h.event(Event::Log(l.verdict(score, end)));
                    if l.beaten(score, end, at) {
                        h.event(Event::Log("🤝 perangkat lain lebih dekat ke pengguna, dia yang menjawab".into()));
                        continue;
                    }
                }
            }
            mark_id += 1;
            let mark = board.lock().unwrap().mark(mark_id, (u.tail_secs * 1000.0) as u32).then_some(mark_id);
            match handle(a, &h, &out, listen, u, mark) {
                Ok(next) => listen = next,
                Err(e) => {
                    h.event(Event::Log(format!("error: {e}")));
                    listen = Listen::Idle;
                }
            }
            // Audio heard while thinking/speaking is stale (and partly our own voice): start fresh.
            while mic_rx.try_recv().is_ok() {}
            vad = Vad::default();
        }
    }
}

/// While the app is near and talking to us it is the brain: stop listening and say so.
fn standby_if_host(mic_rx: &Receiver<Vec<i16>>) -> bool {
    if !host_alive() {
        return false;
    }
    LISTEN.store(false, Ordering::Relaxed);
    set_status("standby: app pendamping di dekat, dia yang jadi otak");
    while mic_rx.try_recv().is_ok() {}
    true
}

fn tick(listen: &mut Listen, cam_until: &mut Option<Instant>, vad: &Vad) {
    let now = Instant::now();
    if vad.speaking() {
        *cam_until = Some(now + CAM_IDLE);
        if let Listen::Awake(t) = listen {
            *t = (*t).max(now + LISTEN_FOR);
        }
    }
    if cam_until.is_some_and(|t| now > t) {
        *cam_until = None;
        WATCH.store(false, Ordering::Relaxed);
    }
    if matches!(listen, Listen::Awake(t) if now > *t) {
        *listen = Listen::Idle;
    }
}

fn handle(agent: &mut Agent, host: &Arc<FwHost>, out: &I2sOut, listen: Listen, u: Utterance, mark: Option<u32>) -> Result<Listen, String> {
    let Stt::Api(stt_ep) = agent.cfg.stt.clone() else { return Err("STT harus lewat API".into()) };
    // Owner check like the apps', with the model on the linked phone: asked before STT, read after it.
    let vp = host.load("vp").and_then(|j| sora_core::voice::Voiceprint::from_json(&j).map(|v| (v, j)));
    let check = vp.as_ref().map(|(_, j)| crate::phone::verify(&u.pcm, j));
    let mut stt = |pcm: &[i16], prompt: Option<&str>| speech::transcribe(&EspHttp, &stt_ep, pcm, prompt);
    let heard = match listen {
        Listen::Idle => hear_wake(&mut stt, &**host, &agent.cfg.wake, &u.pcm)?,
        Listen::Awake(_) => hear_command(&mut stt, &**host, &agent.cfg, &u.pcm)?,
    };
    if heard != Heard::NotWake {
        match (check, &vp) {
            (Some(Ok(rx)), Some((v, _))) => match rx.recv_timeout(Duration::from_secs(4)).map(|(ok, t)| if ok { t.parse::<f32>().map_err(|e| e.to_string()) } else { Err(t) }) {
                Ok(Ok(score)) if score >= v.threshold => host.event(Event::Log(format!("suara: skor {score:.2} (ambang {:.2}) → pemilik", v.threshold))),
                Ok(Ok(score)) => {
                    host.event(Event::Log(format!("suara: skor {score:.2} (ambang {:.2}) → bukan pemilik, diabaikan", v.threshold)));
                    return Ok(listen);
                }
                Ok(Err(e)) => host.event(Event::Log(format!("cek suara pemilik gagal ({e}), tetap dijawab"))),
                Err(_) => host.event(Event::Log("cek suara pemilik: HP tidak menjawab, tetap dijawab".into())),
            },
            (Some(Err(e)), _) => host.event(Event::Log(format!("tanpa cek suara pemilik: {e}"))),
            _ => host.event(Event::Log("tanpa cek suara pemilik: belum direkam (rekam di app laptop)".into())),
        }
    }
    // Woken from waiting for the wake word: the last talk is over (saved to /sessions), like the phone and desktop.
    if matches!(listen, Listen::Idle) && heard != Heard::NotWake {
        agent.reset();
    }
    let text = match heard {
        Heard::NotWake => return Ok(listen),
        Heard::WakeOnly => {
            chime(out);
            return Ok(Listen::Awake(Instant::now() + LISTEN_FOR));
        }
        Heard::Stop => return Ok(Listen::Awake(Instant::now() + FOLLOW_UP_FOR)),
        Heard::Command(t) => t,
    };
    host.event(Event::Log(format!("perintah: {text}")));
    *host.mark.lock().unwrap() = mark;
    LISTEN.store(false, Ordering::Relaxed);
    let tts = agent.cfg.tts.clone();
    let voice = agent.cfg.voice.clone();
    // shortcut: the "let me check" line is spoken before the tools run (the app overlaps them on a second
    // thread); overlap here once a second TLS session fits comfortably in RAM.
    let reply = agent.ask(&EspHttp, &**host, text, &mut |line| {
        if let Some(e) = &tts {
            speech::say(&EspHttp, &**host, out, e, &voice, line);
        }
    });
    // the account's subscription or quota: said plainly (the server lets exactly this line through to the voice)
    if let (Err(err), Some(e)) = (&reply, &tts) {
        if let Some(line) = sora_core::net::blocked(err) {
            speech::say(&EspHttp, &**host, out, e, &voice, &line);
        }
    }
    let reply = reply?;
    if let (Some(r), Some(e)) = (reply, &tts) {
        speech::say(&EspHttp, &**host, out, e, &voice, &r);
    }
    LISTEN.store(true, Ordering::Relaxed);
    agent.save_session(&EspHttp, &**host);
    if agent.ended {
        host.event(Event::Log("👋 percakapan selesai".into()));
        return Ok(Listen::Idle);
    }
    Ok(Listen::Awake(Instant::now() + FOLLOW_UP_FOR))
}
