mod assistant;
mod link;
mod presence;
mod speaker;


use eframe::egui;
use egui::{Color32, RichText};
use link::{Event, Link};
use protocol::*;
use std::collections::{BTreeMap, VecDeque};
use std::time::{Duration, Instant};

fn main() -> eframe::Result {
    let opts = eframe::NativeOptions {
        viewport: egui::ViewportBuilder::default().with_inner_size([1180.0, 780.0]).with_title("Sora · ESP32-S3"),
        ..Default::default()
    };
    eframe::run_native("Sora", opts, Box::new(|cc| Ok(Box::new(App::new(cc.egui_ctx.clone())))))
}

#[derive(PartialEq, Clone, Copy)]
enum Tab {
    Assistant,
    Wifi,
    Bluetooth,
}

struct App {
    ctx: egui::Context,
    ports: Vec<String>,
    port: String,
    link: Option<Link>,
    tab: Tab,
    info: Option<DeviceInfo>,
    ping_sent: BTreeMap<u32, Instant>,
    ping_ms: Option<f32>,
    ping_seq: u32,
    last_poll: Instant,
    last_rx: Option<Instant>,
    corrupt: u32,
    /// Bluetooth presence of the glasses: the app is the brain only while they're near.
    presence: presence::Presence,
    near: presence::State,
    last_wifi_try: Option<Instant>,
    aps: Vec<WifiAp>,
    wifi_scanning: bool,
    ssid: String,
    password: String,
    wifi: WifiStatus,
    ble: Vec<BleDevice>,
    ble_scanning: bool,
    ble_adv: bool,
    /// Voice assistant; Err = .env variables still missing, so it never starts.
    ai: Result<assistant::Assistant, Vec<String>>,
    chat: Vec<Chat>,
    ai_status: Option<String>,
    ai_input: String,
    listen: Listen,
    vad: sora_core::vad::Vad,
    /// Last 3 s of the always-on mic stream (meter + waveform).
    live: VecDeque<i16>,
    last_audio: Option<Instant>,
    /// The camera watches (wakes from standby) until then; it starts when speech starts.
    cam_until: Option<Instant>,
    /// Utterance that finished while the previous one was still being wake-checked.
    pending: Option<(Vec<i16>, Option<u32>)>,
    /// Ids for frames pinned on the board (`CamMark`).
    mark_id: u32,
    chime: std::path::PathBuf,
    /// Owner voiceprint threshold (None = not enrolled, answers anyone).
    voice: Option<f32>,
    /// Some(takes recorded) while enrolling the owner's voice.
    enroll: Option<usize>,
    /// State to return to if a command turns out not to be the owner's voice.
    resume: Option<Listen>,
    /// Speech heard while busy, waiting for the barge-in verdict: (id, audio, frame mark, owner?).
    barge: Option<(u64, Vec<i16>, Option<u32>, Option<bool>)>,
    barge_id: u64,
    /// The utterance in progress was already sent for an early barge-in check.
    barge_early: bool,
    /// Session spend reported by the providers, and Tavily searches.
    usd: f64,
    searches: u32,
    log: VecDeque<String>,
    notice: Option<String>,
    started: Instant,
}

impl App {
    fn new(ctx: egui::Context) -> Self {
        let ports = link::list_ports();
        let port = ports.iter().find(|p| p.contains("ttyACM") || p.contains("ttyUSB")).cloned().unwrap_or_default();
        let mut app = Self {
            ctx: ctx.clone(),
            ports,
            port,
            link: None,
            tab: Tab::Assistant,
            info: None,
            ping_sent: BTreeMap::new(),
            ping_ms: None,
            ping_seq: 0,
            last_poll: Instant::now(),
            last_rx: None,
            corrupt: 0,
            presence: presence::Presence::spawn(ctx.clone(), env_var("PRESENCE_RSSI").and_then(|v| v.parse().ok()).unwrap_or(-85.0)),
            near: presence::State::Unknown,
            last_wifi_try: None,
            aps: vec![],
            wifi_scanning: false,
            ssid: String::new(),
            password: String::new(),
            wifi: WifiStatus::Disconnected,
            ble: vec![],
            ble_scanning: false,
            ble_adv: false,
            ai: assistant::load_config().map(|c| assistant::Assistant::spawn(c, ctx.clone())),
            chat: vec![],
            ai_status: None,
            ai_input: String::new(),
            listen: Listen::Idle,
            vad: sora_core::vad::Vad::default(),
            live: VecDeque::new(),
            last_audio: None,
            cam_until: None,
            pending: None,
            mark_id: 0,
            chime: write_chime(),
            voice: None,
            enroll: None,
            resume: None,
            barge: None,
            barge_id: 0,
            barge_early: false,
            usd: 0.0,
            searches: 0,
            log: VecDeque::new(),
            notice: None,
            started: Instant::now(),
        };
        if !app.port.is_empty() {
            app.connect();
        }
        app
    }

    fn log(&mut self, s: impl Into<String>) {
        let t = self.started.elapsed().as_secs_f32();
        self.log.push_back(format!("{t:8.1}s  {}", s.into()));
        while self.log.len() > 400 {
            self.log.pop_front();
        }
    }

    fn connect(&mut self) {
        self.link = None;
        match Link::open(&self.port, self.ctx.clone()) {
            Ok(l) => {
                self.log(format!("terhubung ke {} @ {} baud", self.port, BAUD));
                self.link = Some(l);
                self.send(Request::GetInfo);
                self.ping();
            }
            Err(e) => {
                self.log(format!("gagal konek: {e}"));
                self.notice = Some(e);
            }
        }
    }

    fn send(&mut self, r: Request) {
        let Some(l) = self.link.as_mut() else { return };
        if let Err(e) = l.send(&r) {
            self.log(format!("kirim gagal: {e}"));
            self.link = None;
        }
    }

    fn ping(&mut self) {
        self.ping_seq += 1;
        self.ping_sent.insert(self.ping_seq, Instant::now());
        self.send(Request::Ping(self.ping_seq));
    }

    fn handle(&mut self, r: Response) {
        self.last_rx = Some(Instant::now());
        match r {
            Response::Pong(n) => {
                if let Some(t) = self.ping_sent.remove(&n) {
                    self.ping_ms = Some(t.elapsed().as_secs_f32() * 1000.0);
                }
                self.ping_sent.retain(|_, t| t.elapsed() < Duration::from_secs(5));
            }
            Response::Info(i) => {
                if let Ok(a) = &self.ai {
                    let s = format!(
                        "perangkat: board {} terhubung ke PC via USB (belum pakai baterai), suhu chip {}, menyala {}, kamera {}, \
                         kartu SD terpasang untuk menyimpan foto",
                        i.chip,
                        i.temp_c.map_or("-".into(), |t| format!("{t:.0} °C")),
                        fmt_uptime(i.uptime_ms),
                        i.camera_sensor.clone().unwrap_or_else(|| "tidak terdeteksi".into()),
                    );
                    let s = match &i.phone {
                        Some(p) => format!("{s}; HP \"{p}\" terhubung ke kacamata (tools HP tersedia)"),
                        None => format!("{s}; HP tidak terhubung"),
                    };
                    if let Ok(mut g) = a.sysinfo.lock() {
                        *g = s;
                    }
                    *a.location.lock().unwrap() = i.location;
                    if i.phone.is_none() {
                        a.phone_tools.lock().unwrap().clear();
                    }
                }
                if i.phone.is_some() {
                    self.send(Request::ExtraTools); // refresh what the phone offers
                }
                self.info = Some(i);
            }
            Response::WifiScan(aps) => {
                self.wifi_scanning = false;
                self.log(format!("wifi scan: {} AP", aps.len()));
                self.aps = aps;
            }
            Response::Wifi(s) => {
                self.log(format!("wifi: {s:?}"));
                self.wifi = s;
            }
            Response::BleScan(d) => {
                self.ble_scanning = false;
                self.log(format!("ble scan: {} perangkat", d.len()));
                self.ble = d;
            }
            Response::BleAdvertising(on) => self.ble_adv = on,
            Response::ExtraTools(json) => {
                if let Ok(a) = &self.ai {
                    *a.phone_tools.lock().unwrap() = serde_json::from_str(&json).unwrap_or_default();
                }
            }
            Response::ExtraResult { id, ok, text } => {
                if let Ok(a) = &self.ai {
                    let _ = a.extra.send((id, ok, text));
                }
            }
            Response::Ok => {}
            Response::Audio(_) if self.passive() => {}
            Response::Audio(b) => {
                self.last_audio = Some(Instant::now());
                let s = samples(&b);
                self.live.extend(&s);
                while self.live.len() > MIC_RATE as usize * 3 {
                    self.live.pop_front();
                }
                if self.ai.is_ok() {
                    let was = self.vad.speaking();
                    let done = self.vad.push(&s);
                    // Wake the camera the moment speech starts: it's ready in ~0.15 s, well before the
                    // utterance ends, which is when the photo is taken.
                    if !was && (self.vad.speaking() || !done.is_empty()) {
                        self.cam_wake();
                    }
                    // Barge-in: 1.5 s into speech while it's answering, ask whose voice it is, so a
                    // "stop / bukan itu…" cuts the reply off without waiting for the sentence to end.
                    if !self.vad.speaking() {
                        self.barge_early = false;
                    } else if self.listen == Listen::Busy && !self.barge_early && self.vad.current().len() >= speaker::PART {
                        self.barge_early = true;
                        self.barge_id += 1;
                        let (id, pcm) = (self.barge_id, self.vad.current().to_vec());
                        if let Ok(a) = &self.ai {
                            a.check_barge(id, pcm);
                        }
                    }
                    for u in done {
                        self.on_utterance(u);
                    }
                }
            }
            // BOOT button = "wake" without saying the wake word (like tapping the mic icon).
            Response::Button(true) => {
                if self.ai.is_ok() && self.listen == Listen::Idle && !self.passive() {
                    self.wake(true);
                }
            }
            Response::Button(false) => {}
            Response::Photo { jpeg, saved, .. } => {
                if let Some(Err(e)) = &saved {
                    self.log(format!("simpan foto ke SD gagal: {e}"));
                }
                if let Ok(a) = &self.ai {
                    let _ = a.photo.send(Ok((jpeg, saved)));
                }
            }
            Response::Error(e) => {
                self.log(format!("error dari board: {e}"));
                self.notice = Some(e);
                self.wifi_scanning = false;
                self.ble_scanning = false;
            }
            Response::Log(s) => self.log(format!("[board] {s}")),
        }
    }

    fn poll(&mut self) {
        let mut events = vec![];
        if let Some(l) = &self.link {
            while let Ok(e) = l.rx.try_recv() {
                events.push(e);
            }
        }
        let mut ai_events = vec![];
        if let Ok(a) = &self.ai {
            while let Ok(e) = a.rx.try_recv() {
                ai_events.push(e);
            }
        }
        for e in ai_events {
            self.ai_event(e);
        }
        for e in events {
            match e {
                Event::Msg(r) => self.handle(r),
                Event::Corrupt => self.corrupt += 1,
                Event::Closed(e) => {
                    self.log(format!("koneksi putus: {e}"));
                    self.link = None;
                }
            }
        }
        let state = self.presence.update();
        if state != self.near {
            match state {
                presence::State::Away => {
                    self.log("🚶 kacamata di luar jangkauan Bluetooth → app mundur, Sora jalan mandiri di kacamata");
                    self.listen = Listen::Idle;
                    self.cam_until = None;
                }
                presence::State::Near => self.log("📶 kacamata dekat lagi → app jadi otak"),
                presence::State::Unknown => {}
            }
            self.near = state;
        }
        // No cable: reach the glasses over WiFi at the address in their beacon.
        if self.link.is_none() && !self.passive() && self.last_wifi_try.is_none_or(|t| t.elapsed() > Duration::from_secs(5)) {
            self.last_wifi_try = Some(Instant::now());
            let usb = link::list_ports().into_iter().find(|p| p.contains("ttyACM") || p.contains("ttyUSB"));
            if let Some(p) = usb.or_else(|| self.presence.seen().ip.map(link::wifi_name)) {
                self.port = p;
                self.connect();
            }
        }
        // Passive (glasses away): send nothing at all — any request would make them stand by again.
        if self.link.is_some() && !self.passive() && self.last_poll.elapsed() > Duration::from_secs(2) {
            self.last_poll = Instant::now();
            self.send(Request::GetInfo);
            self.ping();
            // Mic is always on; this also restarts it (and a watching camera) after a board reset or reconnect.
            if self.last_audio.is_none_or(|t| t.elapsed() > Duration::from_millis(1500)) {
                self.send(Request::Mic(true));
            }
            if self.cam_awake() {
                self.cam_watch(); // idempotent; brings the camera back after a board reset
            }
        }
        if self.vad.speaking() {
            self.cam_until = self.cam_until.map(|t| t.max(Instant::now() + CAM_IDLE));
        }
        if self.cam_until.is_some_and(|t| Instant::now() > t) {
            self.cam_until = None;
            self.send(Request::CamWatch(false));
        }
        if let Listen::Awake(until) = self.listen {
            if self.vad.speaking() {
                self.listen = Listen::Awake(until.max(Instant::now() + LISTEN_FOR));
            } else if Instant::now() > until {
                self.listen = Listen::Idle;
            }
        }
    }

    /// Glasses out of Bluetooth range: they run Sora themselves; the app only watches.
    fn passive(&self) -> bool {
        self.near == presence::State::Away
    }

    fn out_dir() -> std::path::PathBuf {
        let d = std::env::home_dir().unwrap_or_else(|| ".".into()).join("esp32-checker");
        let _ = std::fs::create_dir_all(&d);
        d
    }

    // ---------------- UI ----------------

    fn top_bar(&mut self, ui: &mut egui::Ui) {
        ui.horizontal(|ui| {
            ui.label("Port:");
            egui::ComboBox::from_id_salt("port").selected_text(if self.port.is_empty() { "-" } else { &self.port }).show_ui(ui, |ui| {
                let wifi = self.presence.seen().ip.map(link::wifi_name);
                for p in self.ports.clone().into_iter().chain(wifi) {
                    ui.selectable_value(&mut self.port, p.clone(), p);
                }
            });
            if ui.button("⟳").on_hover_text("refresh daftar port").clicked() {
                self.ports = link::list_ports();
            }
            if self.link.is_some() {
                if ui.button("Putuskan").clicked() {
                    self.link = None;
                    self.log("diputus");
                }
                if ui.button("Reset board").on_hover_text("pulse EN lewat RTS").clicked() {
                    if let Some(l) = self.link.as_mut() {
                        l.hard_reset();
                    }
                    self.log("board di-reset");
                }
            } else if ui.button("Hubungkan").clicked() {
                self.connect();
            }
            ui.separator();
            let alive = self.last_rx.is_some_and(|t| t.elapsed() < Duration::from_secs(5));
            let (c, t) = match (&self.link, alive) {
                (None, _) => (Color32::GRAY, "tidak terhubung".to_string()),
                (Some(_), false) => (Color32::from_rgb(230, 160, 0), "port terbuka, firmware belum menjawab".to_string()),
                (Some(_), true) => (Color32::from_rgb(60, 190, 90), format!("online · ping {:.0} ms", self.ping_ms.unwrap_or(0.0))),
            };
            ui.colored_label(c, format!("● {t}{}", if self.link.as_ref().is_some_and(|l| l.is_wifi()) { " (WiFi)" } else { "" }));
            let seen = self.presence.seen();
            let (pc, pt) = match self.near {
                presence::State::Near => (Color32::from_rgb(60, 190, 90), format!("📶 kacamata dekat ({:.0} dBm)", seen.rssi.unwrap_or(0.0))),
                presence::State::Away => (Color32::from_rgb(230, 160, 0), "🚶 di luar jangkauan: Sora mandiri".to_string()),
                presence::State::Unknown => (Color32::GRAY, format!("Bluetooth: {}", seen.error.unwrap_or_else(|| "memindai…".into()))),
            };
            ui.colored_label(pc, pt).on_hover_text(format!(
                "Patokan: sinyal Bluetooth kacamata ≥ {:.0} dBm (PRESENCE_RSSI di .env) dan terdengar dalam 8 detik terakhir.",
                self.presence.threshold
            ));
            if let (Some(i), true) = (&self.info, alive) {
                ui.label(RichText::new(format!(
                    "{} · {} · RAM bebas {} KB (min {} KB) · PSRAM bebas {:.1} MB",
                    i.temp_c.map_or("-".into(), |t| format!("{t:.0} °C")),
                    fmt_uptime(i.uptime_ms),
                    i.heap_free / 1024,
                    i.heap_min_free / 1024,
                    i.psram_free as f32 / 1048576.0
                ))
                .weak())
                .on_hover_text(format!("{} · reset terakhir: {}", i.fw_version, i.reset_reason));
            }
            if self.corrupt > 0 {
                ui.label(RichText::new(format!("frame rusak: {}", self.corrupt)).weak())
                    .on_hover_text("biasanya log boot saat reset; aman diabaikan kalau tidak terus naik");
            }
        });
        ui.horizontal(|ui| {
            for (t, name) in [(Tab::Assistant, "Asisten"), (Tab::Wifi, "WiFi"), (Tab::Bluetooth, "Bluetooth")] {
                ui.selectable_value(&mut self.tab, t, name);
            }
        });
    }

    fn wifi_tab(&mut self, ui: &mut egui::Ui) {
        ui.horizontal(|ui| {
            if ui.add_enabled(!self.wifi_scanning, egui::Button::new("Scan jaringan")).clicked() {
                self.wifi_scanning = true;
                self.send(Request::WifiScan);
            }
            if self.wifi_scanning {
                ui.spinner();
            }
        });
        ui.add_space(4.0);
        egui::ScrollArea::vertical().max_height(300.0).show(ui, |ui| {
            egui::Grid::new("aps").num_columns(5).striped(true).spacing([18.0, 4.0]).show(ui, |ui| {
                for h in ["SSID", "Sinyal", "Channel", "Keamanan", "BSSID"] {
                    ui.label(RichText::new(h).strong());
                }
                ui.end_row();
                for ap in self.aps.clone() {
                    let name = if ap.ssid.is_empty() { "(tersembunyi)".to_string() } else { ap.ssid.clone() };
                    if ui.selectable_label(self.ssid == ap.ssid, name).clicked() {
                        self.ssid = ap.ssid.clone();
                    }
                    ui.label(format!("{} dBm {}", ap.rssi, bars(ap.rssi)));
                    ui.label(ap.channel.to_string());
                    ui.label(&ap.auth);
                    ui.label(RichText::new(mac(&ap.bssid)).monospace());
                    ui.end_row();
                }
            });
        });
        ui.separator();
        ui.heading("Koneksi");
        ui.horizontal(|ui| {
            ui.label("SSID");
            ui.text_edit_singleline(&mut self.ssid);
            ui.label("Password");
            ui.add(egui::TextEdit::singleline(&mut self.password).password(true));
        });
        ui.horizontal(|ui| {
            if ui.button("Hubungkan").clicked() {
                let (ssid, password) = (self.ssid.clone(), self.password.clone());
                self.wifi = WifiStatus::Connecting;
                self.send(Request::WifiConnect { ssid, password });
            }
            if ui.button("Putuskan").clicked() {
                self.send(Request::WifiDisconnect);
            }
        });
        ui.label(match &self.wifi {
            WifiStatus::Disconnected => "Status: tidak terhubung".to_string(),
            WifiStatus::Connecting => "Status: menghubungkan…".to_string(),
            WifiStatus::Connected { ip, gateway, rssi } => format!("Status: terhubung · IP {ip} · gateway {gateway} · {rssi} dBm"),
            WifiStatus::Failed(e) => format!("Status: gagal — {e}"),
        });
        ui.label(RichText::new("WiFi baru dinyalakan di board saat pertama dipakai (hemat RAM). Password hanya dikirim lewat USB, tidak disimpan.").weak().small());
    }

    fn ble_tab(&mut self, ui: &mut egui::Ui) {
        ui.horizontal(|ui| {
            if ui.add_enabled(!self.ble_scanning, egui::Button::new("Scan BLE (5 detik)")).clicked() {
                self.ble_scanning = true;
                self.send(Request::BleScan { seconds: 5 });
            }
            if self.ble_scanning {
                ui.spinner();
            }
            ui.separator();
            let mut adv = self.ble_adv;
            if ui.checkbox(&mut adv, "Advertise sebagai \"ESP32S3-Sora\"").changed() {
                self.send(Request::BleAdvertise(adv));
            }
        });
        ui.label(RichText::new("Disiapkan untuk komunikasi antar perangkat. Advertise: cari \"ESP32S3-Sora\" dari HP (nRF Connect).").weak().small());
        ui.add_space(4.0);
        egui::ScrollArea::vertical().show(ui, |ui| {
            egui::Grid::new("ble").num_columns(3).striped(true).spacing([18.0, 4.0]).show(ui, |ui| {
                for h in ["Alamat", "Nama", "Sinyal"] {
                    ui.label(RichText::new(h).strong());
                }
                ui.end_row();
                let mut list = self.ble.clone();
                list.sort_by_key(|d| -(d.rssi as i32));
                for d in list {
                    ui.label(RichText::new(&d.addr).monospace());
                    ui.label(d.name.clone().unwrap_or_else(|| "-".into()));
                    ui.label(format!("{} dBm {}", d.rssi, bars(d.rssi)));
                    ui.end_row();
                }
            });
        });
    }

    /// Pins on the board the full-resolution frame from `ago` seconds back (when speech ended), so the
    /// photo shows what the user was pointing at, not where the device is a second later. Nothing is
    /// transferred until a camera tool asks for it. None when the camera isn't running.
    fn mark_at(&mut self, ago: f32) -> Option<u32> {
        if !self.cam_awake() {
            return None;
        }
        self.mark_id += 1;
        let id = self.mark_id;
        self.send(Request::CamMark { id, ago_ms: (ago * 1000.0) as u32 });
        Some(id)
    }

    /// The camera was asked to watch (it keeps full frames on the board); a mark from before it settles
    /// just finds no frame, which the board reports in its log.
    fn cam_awake(&self) -> bool {
        self.cam_until.is_some()
    }

    /// Assistant camera: full-resolution frames stay on the board until a tool asks for one. Mirror
    /// is re-sent every time so it survives a board reset.
    fn cam_watch(&mut self) {
        self.send(Request::CamMirror(true));
        self.send(Request::CamWatch(true));
    }

    /// Keep the camera awake for at least `d`; starts it if it was asleep (sensor standby saves battery).
    fn cam_wake_for(&mut self, d: Duration) {
        if self.cam_until.is_none() {
            self.cam_watch();
        }
        self.cam_until = Some(self.cam_until.unwrap_or(Instant::now()).max(Instant::now() + d));
    }

    fn cam_wake(&mut self) {
        self.cam_wake_for(CAM_IDLE);
    }

    fn on_utterance(&mut self, u: sora_core::vad::Utterance) {
        if let (Some(_), Ok(a)) = (self.enroll, &self.ai) {
            a.send(assistant::Job::Enroll(u.pcm));
            return;
        }
        let photo = self.mark_at(u.tail_secs);
        let Ok(a) = &self.ai else { return };
        match self.listen {
            Listen::Idle => {
                a.send(assistant::Job::Wake { pcm: u.pcm, mark: photo });
                self.listen = Listen::Checking;
            }
            Listen::Checking => self.pending = Some((u.pcm, photo)),
            Listen::Awake(_) => {
                a.send(assistant::Job::Command { pcm: u.pcm, mark: photo });
                self.resume = Some(self.listen);
                self.listen = Listen::Busy;
            }
            // Spoken while it was answering: if it's the owner, the answer is cancelled and this becomes
            // the next command (sent once the cancelled job has wound down, see `flush_barge`).
            Listen::Busy => {
                self.barge_id += 1;
                a.check_barge(self.barge_id, u.pcm.clone());
                self.barge = Some((self.barge_id, u.pcm, photo, None));
            }
        }
    }

    /// Sends the interrupting utterance as a command once its owner verdict is in and the cancelled
    /// job has finished (the two arrive in either order).
    fn flush_barge(&mut self) {
        match self.barge.as_ref().map(|b| b.3) {
            Some(Some(false)) => self.barge = None,
            Some(Some(true)) if self.listen != Listen::Busy => {
                let (_, pcm, photo, _) = self.barge.take().unwrap();
                if let Ok(a) = &self.ai {
                    a.send(assistant::Job::Command { pcm, mark: photo });
                    self.resume = Some(Listen::Awake(Instant::now() + FOLLOW_UP_FOR));
                    self.listen = Listen::Busy;
                }
            }
            _ => {}
        }
    }

    fn start_enroll(&mut self) {
        if let Ok(a) = &self.ai {
            a.send(assistant::Job::EnrollStart);
            self.enroll = Some(0);
            self.pending = None;
        }
    }

    fn wake(&mut self, chime: bool) {
        if chime {
            if let Err(e) = std::process::Command::new("aplay").arg("-q").arg(&self.chime).spawn() {
                self.log(format!("bunyi gagal (aplay): {e}"));
            }
        }
        self.listen = Listen::Awake(Instant::now() + if chime { LISTEN_FOR } else { FOLLOW_UP_FOR });
    }

    fn ai_event(&mut self, e: assistant::Out) {
        use assistant::Out;
        match e {
            Out::Status(s) => self.ai_status = Some(code_text(&s)),
            Out::Log(s) => self.log(s),
            Out::Heard(t) => self.chat.push(Chat::User(format!("🎤 {t}"))),
            Out::Tool(t) => self.chat.push(Chat::Tool(t)),
            Out::Reply(t) => self.chat.push(Chat::Bot(t)),
            Out::ReplyPart(_) | Out::Saved(_) => {}
            Out::Error(e) => self.chat.push(Chat::Err(e)),
            Out::Done(next) => {
                self.ai_status = None;
                let pending = self.pending.take();
                match next {
                    assistant::Next::Idle => {
                        self.listen = Listen::Idle;
                        // The queued utterance may itself be the wake word.
                        if let (Some((pcm, photo)), Ok(a)) = (pending, &self.ai) {
                            a.send(assistant::Job::Wake { pcm, mark: photo });
                            self.listen = Listen::Checking;
                        }
                    }
                    assistant::Next::Listen { chime } => {
                        self.wake(chime);
                        // Spoken right after the wake word, while it was still being checked: that's the command.
                        if let (Some((pcm, photo)), Ok(a)) = (pending, &self.ai) {
                            a.send(assistant::Job::Command { pcm, mark: photo });
                            self.resume = Some(self.listen);
                            self.listen = Listen::Busy;
                        }
                    }
                    assistant::Next::Rejected => self.listen = self.resume.take().unwrap_or(Listen::Idle),
                }
                self.flush_barge();
            }
            Out::Voice(t) => self.voice = t,
            Out::Barge { id, owner } => {
                if owner {
                    self.log("⏹ dipotong oleh suara pemilik");
                }
                if let Some(b) = self.barge.as_mut().filter(|b| b.0 == id) {
                    b.3 = Some(owner);
                }
                self.flush_barge();
            }
            Out::NeedExtra { id, name, args } => {
                if self.link.is_some() {
                    self.send(Request::ExtraCall { id, name, args });
                } else if let Ok(a) = &self.ai {
                    let _ = a.extra.send((id, false, "kacamata tidak terhubung".into()));
                }
            }
            Out::NeedPhoto { mark, save } => {
                if self.link.is_some() {
                    self.send(Request::CamPhoto { id: mark, save });
                } else if let Ok(a) = &self.ai {
                    let _ = a.photo.send(Err("board tidak terhubung".into()));
                }
            }
            Out::Usage { usd, searches } => {
                self.usd += usd;
                self.searches += searches;
            }
            Out::Enrolled(n) => {
                if self.enroll.is_some() {
                    self.enroll = (n < assistant::ENROLL_TAKES).then_some(n);
                }
            }
            Out::Photo(jpeg) => match image::load_from_memory_with_format(&jpeg, image::ImageFormat::Jpeg) {
                Ok(img) => {
                    let rgb = img.to_rgb8();
                    let ci = egui::ColorImage::from_rgb([rgb.width() as usize, rgb.height() as usize], rgb.as_raw());
                    let t = self.ctx.load_texture(format!("ai-photo-{}", self.chat.len()), ci, egui::TextureOptions::LINEAR);
                    self.chat.push(Chat::Photo(t));
                }
                Err(e) => self.chat.push(Chat::Err(format!("foto rusak: {e}"))),
            },
        }
    }

    fn assistant_tab(&mut self, ui: &mut egui::Ui) {
        let missing = match &self.ai {
            Ok(_) => None,
            Err(m) => Some(m.clone()),
        };
        if let Some(missing) = missing {
            ui.heading("Asisten nonaktif");
            ui.label(format!("Lengkapi file .env lalu klik Muat ulang:\n{}", std::path::Path::new(assistant::ENV_PATH).display()));
            ui.add_space(4.0);
            for m in &missing {
                ui.colored_label(Color32::from_rgb(220, 70, 70), format!("✗ {m}"));
            }
            ui.add_space(6.0);
            if ui.button("⟳ Muat ulang .env").clicked() {
                self.ai = assistant::load_config().map(|c| assistant::Assistant::spawn(c, self.ctx.clone()));
            }
            return;
        }
        egui::Panel::right("ai_side").default_size(380.0).resizable(true).show(ui, |ui| self.assistant_side(ui));
        egui::CentralPanel::default().show(ui, |ui| self.assistant_chat(ui));
    }

    /// Camera state + mic meter next to the chat, so the inputs the assistant uses stay visible.
    fn assistant_side(&mut self, ui: &mut egui::Ui) {
        let awake = self.cam_awake();
        ui.horizontal(|ui| {
            ui.label(RichText::new("Kamera").strong());
            if ui.small_button("👁 Lihat 10 s").on_hover_text("bangunkan kamera untuk mengarahkan").clicked() {
                self.cam_wake_for(Duration::from_secs(10));
            }
        });
        let (c, t) = if awake {
            (Color32::from_rgb(60, 190, 90), "● aktif · foto 1600×1200 saat kamu selesai bicara")
        } else {
            (Color32::GRAY, "💤 tidur, bangun saat kamu bicara (hemat baterai)")
        };
        ui.colored_label(c, RichText::new(t).small());
        ui.add_space(10.0);
        ui.horizontal(|ui| {
            ui.label(RichText::new("Mikrofon").strong());
            if self.vad.speaking() {
                ui.colored_label(Color32::from_rgb(220, 70, 70), "● suara terdeteksi");
            } else {
                ui.label(RichText::new("hening").weak());
            }
        });
        let live: Vec<i16> = self.live.iter().copied().collect();
        mic_meter(ui, &live, 90.0);
    }

    fn assistant_chat(&mut self, ui: &mut egui::Ui) {
        let busy = self.listen == Listen::Busy;
        let wake = self.ai.as_ref().map(|a| a.cfg.wake.clone()).unwrap_or_default();
        let (color, text) = match self.listen {
            Listen::Idle => (Color32::GRAY, format!("💤 Ucapkan \"{wake}\" lalu perintahmu")),
            Listen::Checking => (Color32::GRAY, "… memeriksa kata panggilan".to_string()),
            Listen::Awake(_) => (Color32::from_rgb(60, 140, 230), "🎙 Mendengarkan… bicara sekarang".to_string()),
            Listen::Busy => (Color32::from_rgb(230, 160, 0), format!("⏳ {}", self.ai_status.clone().unwrap_or("memproses…".into()))),
        };
        if let Some(n) = self.enroll {
            let lines = [
                wake.clone(),
                format!("{wake}, ini apa?"),
                format!("{wake}, cari kafe terdekat"),
                format!("{wake}, terjemahkan tulisan ini"),
                format!("{wake}, gimana cuaca hari ini?"),
            ];
            ui.label(RichText::new(format!("🗣 Daftar suara {}/{}: ucapkan", n + 1, lines.len())).size(18.0).color(Color32::from_rgb(60, 140, 230)));
            ui.label(RichText::new(format!("«{}»", lines[n.min(lines.len() - 1)])).size(22.0).strong());
            ui.label(RichText::new("Bicara biasa dari posisi pemakaian normal, lalu diam sebentar. Lanjut otomatis.").weak().small());
            if ui.button("Batal").clicked() {
                self.enroll = None;
            }
            ui.separator();
        } else {
            ui.horizontal(|ui| {
                if busy {
                    ui.spinner();
                }
                ui.label(RichText::new(text).size(18.0).color(color));
            });
        }
        ui.horizontal(|ui| {
            match self.voice {
                Some(mut t) => {
                    ui.label(RichText::new("🔒 Hanya suara pemilik").color(Color32::from_rgb(60, 190, 90)));
                    let r = ui.add(egui::Slider::new(&mut t, 0.2..=0.8).text("ambang"))
                        .on_hover_text("Lebih tinggi = lebih ketat. Skor tiap ucapan tampil di Log.");
                    self.voice = Some(t);
                    if r.drag_stopped() || (r.changed() && !r.dragged()) {
                        if let Ok(a) = &self.ai {
                            a.send(assistant::Job::SetThreshold(t));
                        }
                    }
                    if ui.small_button("Daftar ulang").clicked() {
                        self.start_enroll();
                    }
                    if ui.small_button("Hapus").clicked() {
                        if let Ok(a) = &self.ai {
                            a.send(assistant::Job::ForgetVoice);
                        }
                    }
                }
                None => {
                    ui.label(RichText::new("🔓 Merespons semua suara").color(Color32::from_rgb(230, 160, 0)));
                    if self.enroll.is_none() && ui.button("Daftarkan suara saya").clicked() {
                        self.start_enroll();
                    }
                }
            }
        });
        ui.horizontal(|ui| {
            let edit = ui.add_enabled(!busy, egui::TextEdit::singleline(&mut self.ai_input).hint_text("…atau ketik perintah").desired_width(320.0));
            if edit.has_focus() {
                self.cam_wake(); // typed commands get a fresh photo too
            }
            let enter = edit.lost_focus() && ui.input(|i| i.key_pressed(egui::Key::Enter));
            if (ui.add_enabled(!busy, egui::Button::new("Kirim")).clicked() || enter) && !self.ai_input.trim().is_empty() {
                let t = std::mem::take(&mut self.ai_input);
                self.chat.push(Chat::User(t.clone()));
                let mark = self.mark_at(0.0);
                if let Ok(a) = &self.ai {
                    a.send(assistant::Job::Text { text: t, mark });
                }
                self.listen = Listen::Busy;
            }
            if ui.add_enabled(!busy, egui::Button::new("Reset percakapan")).clicked() {
                self.chat.clear();
                if let Ok(a) = &self.ai {
                    a.send(assistant::Job::Reset);
                }
            }
        });
        if let Ok(a) = &self.ai {
            let stt = match &a.cfg.stt {
                assistant::Stt::Local(_) => "LOCAL (Whisper di PC)".to_string(),
                assistant::Stt::Api(e) => format!("{} · {}", e.provider, e.model),
            };
            let tts = a.cfg.tts.as_ref().map_or("NONE".to_string(), |e| format!("{} · {}", e.provider, e.model));
            ui.label(RichText::new(format!("LLM: {} · {}  |  STT: {stt}  |  TTS: {tts}   (ganti di .env)", a.cfg.llm.provider, a.cfg.llm.model)).weak().small());
            ui.label(RichText::new(format!("Biaya sesi ini: ${:.4} (≈ Rp{:.0}) · Tavily {} pencarian · Groq STT gratis (kuota)", self.usd, self.usd * 16_500.0, self.searches)).small());
            let standalone = self.info.as_ref().map(|i| i.assistant.clone()).unwrap_or_default();
            ui.label(RichText::new(format!("Mode mandiri: {standalone}")).weak().small());
            if a.cfg.tts.is_some() {
                let mut on = a.speak.load(std::sync::atomic::Ordering::Relaxed);
                if ui.checkbox(&mut on, "🔊 Balas dengan suara (untuk perintah suara)").changed() {
                    a.speak.store(on, std::sync::atomic::Ordering::Relaxed);
                }
            }
        }
        ui.label(RichText::new("Kirim otomatis setelah jeda 0,8 s. Bicara saat asisten menjawab = memotong («stop» / «gak jadi» = berhenti saja). Setelah dijawab, bisa langsung lanjut bicara 20 s tanpa kata panggilan. Tombol BOOT = bangunkan tanpa kata panggilan.").weak().small());
        ui.separator();
        egui::ScrollArea::vertical().stick_to_bottom(true).auto_shrink([false, false]).show(ui, |ui| {
            for c in &self.chat {
                match c {
                    Chat::User(t) => {
                        ui.label(RichText::new(format!("Kamu: {t}")).strong());
                    }
                    Chat::Tool(t) => {
                        ui.label(RichText::new(format!("🔧 {t}")).monospace().small().weak());
                    }
                    Chat::Photo(t) => {
                        ui.add(egui::Image::from_texture(egui::load::SizedTexture::from_handle(t)).max_height(220.0));
                    }
                    Chat::Bot(t) => {
                        ui.label(RichText::new(t).color(Color32::from_rgb(60, 190, 90)));
                    }
                    Chat::Err(t) => {
                        ui.colored_label(Color32::from_rgb(220, 70, 70), format!("⚠ {t}"));
                    }
                }
                ui.add_space(4.0);
            }
        });
        ui.ctx().request_repaint_after(Duration::from_millis(100));
    }

}

impl eframe::App for App {
    fn logic(&mut self, ctx: &egui::Context, _frame: &mut eframe::Frame) {
        self.poll();
        ctx.request_repaint_after(Duration::from_millis(500));
    }

    fn ui(&mut self, ui: &mut egui::Ui, _frame: &mut eframe::Frame) {
        egui::Panel::top("top").show(ui, |ui| {
            ui.add_space(4.0);
            self.top_bar(ui);
            ui.add_space(2.0);
        });
        egui::Panel::bottom("log").resizable(true).default_size(130.0).show(ui, |ui| {
            ui.horizontal(|ui| {
                ui.label(RichText::new("Log").strong());
                if let Some(n) = self.notice.clone() {
                    ui.separator();
                    ui.label(RichText::new(code_text(&n)).color(Color32::from_rgb(230, 160, 0)));
                    if ui.small_button("✕").clicked() {
                        self.notice = None;
                    }
                }
            });
            egui::ScrollArea::vertical().stick_to_bottom(true).auto_shrink([false, false]).show(ui, |ui| {
                for l in &self.log {
                    ui.label(RichText::new(l).monospace().small());
                }
            });
        });
        egui::CentralPanel::default().show(ui, |ui| match self.tab {
            Tab::Assistant => self.assistant_tab(ui),
            Tab::Wifi => self.wifi_tab(ui),
            Tab::Bluetooth => self.ble_tab(ui),
        });
    }
}

/// Live level bar + last-3-seconds waveform of mic bytes (i16 LE).
fn mic_meter(ui: &mut egui::Ui, s: &[i16], height: f32) {
    let recent = &s[s.len().saturating_sub(MIC_RATE as usize / 10)..]; // last 100 ms
    let rms = (recent.iter().map(|&v| (v as f32).powi(2)).sum::<f32>() / recent.len().max(1) as f32).sqrt();
    // log scale so a quiet room still shows movement and speech fills the bar
    let level = ((rms.max(1.0).log10() - 1.5) / 3.0).clamp(0.0, 1.0);
    ui.add(egui::ProgressBar::new(level).text(format!("level {rms:.0}")));
    let (rect, _) = ui.allocate_exact_size(egui::vec2(ui.available_width(), height), egui::Sense::hover());
    let p = ui.painter();
    p.rect_filled(rect, 4.0, ui.visuals().extreme_bg_color);
    let window = &s[s.len().saturating_sub(MIC_RATE as usize * 3)..]; // last 3 s
    let cols = rect.width() as usize;
    if !window.is_empty() && cols > 0 {
        let per = window.len().div_ceil(cols);
        for (i, chunk) in window.chunks(per).enumerate() {
            let peak = chunk.iter().map(|v| v.unsigned_abs()).max().unwrap_or(0) as f32 / 32768.0;
            let x = rect.left() + i as f32;
            let h = (peak * rect.height() / 2.0).max(0.5);
            p.line_segment([egui::pos2(x, rect.center().y - h), egui::pos2(x, rect.center().y + h)], (1.0, Color32::from_rgb(60, 190, 90)));
        }
    }
}

/// How long to keep listening for a command without the wake word: after the chime, and after a
/// reply (longer, the user is still reading it; there is no voice output yet).
const LISTEN_FOR: Duration = Duration::from_secs(8);
const FOLLOW_UP_FOR: Duration = Duration::from_secs(20);
/// On-demand camera goes back to standby after this long without speech.
const CAM_IDLE: Duration = Duration::from_secs(5);

#[derive(PartialEq, Clone, Copy)]
enum Listen {
    /// Waiting for the wake word.
    Idle,
    /// An utterance is being checked for the wake word.
    Checking,
    /// Woken: the next utterance is a command (until the deadline).
    Awake(Instant),
    Busy,
}

/// Two rising beeps, played when the wake word is recognised.
fn write_chime() -> std::path::PathBuf {
    let tone = |hz: f32, ms: usize| (0..MIC_RATE as usize * ms / 1000).map(move |i| {
        let n = MIC_RATE as usize * ms / 1000;
        let fade = (i.min(n - i) as f32 / 160.0).min(1.0);
        ((i as f32 * hz * std::f32::consts::TAU / MIC_RATE as f32).sin() * 9000.0 * fade) as i16
    });
    let pcm: Vec<u8> = tone(880.0, 90).chain(tone(1320.0, 120)).flat_map(i16::to_le_bytes).collect();
    let p = App::out_dir().join("chime.wav");
    let _ = std::fs::write(&p, wav(&pcm));
    p
}

enum Chat {
    User(String),
    Tool(String),
    Photo(egui::TextureHandle),
    Bot(String),
    Err(String),
}

/// One value from the repo's .env (for app-side settings like PRESENCE_RSSI).
fn env_var(key: &str) -> Option<String> {
    std::fs::read_to_string(assistant::ENV_PATH)
        .ok()?
        .lines()
        .filter_map(|l| l.split_once('='))
        .find(|(k, _)| k.trim() == key)
        .map(|(_, v)| v.trim().to_string())
        .filter(|v| !v.is_empty())
}

fn samples(pcm: &[u8]) -> Vec<i16> {
    pcm.chunks_exact(2).map(|c| i16::from_le_bytes([c[0], c[1]])).collect()
}

fn mac(m: &[u8; 6]) -> String {
    m.iter().map(|b| format!("{b:02x}")).collect::<Vec<_>>().join(":")
}

fn bars(rssi: i8) -> &'static str {
    match rssi {
        r if r >= -55 => "▂▄▆█",
        r if r >= -67 => "▂▄▆",
        r if r >= -78 => "▂▄",
        _ => "▂",
    }
}

fn fmt_uptime(ms: u64) -> String {
    let s = ms / 1000;
    format!("{}j {}m {}d", s / 3600, s / 60 % 60, s % 60)
}

/// The hub sends codes (`activity.web_search`, `notice.unpaired`...) that the Flutter app translates; this UI shows their
/// Indonesian text (same as app_id.arb). Anything else comes back unchanged.
fn code_text(code: &str) -> String {
    let (head, detail) = code.split_once('|').unwrap_or((code, ""));
    match head {
        "activity.web_search" => "Mencari di web…",
        "activity.place_search" => "Mencari tempat…",
        "activity.weather" => "Mengecek cuaca…",
        "activity.camera" => "Melihat lewat kamera…",
        "activity.lists" => "Mengatur daftar…",
        "activity.calendar" => "Membuka kalender…",
        "activity.notes" => "Membuka catatan…",
        "activity.finance" => "Mencatat keuangan…",
        "activity.debts" => "Mencatat hutang piutang…",
        "activity.open_laptop" => "Membuka di laptop…",
        "activity.music" => "Memutar musik…",
        "activity.read_page" => "Membaca halaman…",
        "activity.click" => "Mengklik…",
        "activity.type" => "Mengetik…",
        "activity.scroll" => "Menggulir halaman…",
        "activity.back" => "Kembali ke halaman sebelumnya…",
        "activity.working" => "Mengerjakan…",
        "activity.thinking" => "Berpikir…",
        "activity.hearing" => "mengenali suara…",
        "activity.speaking" => "berbicara…",
        "activity.loading_whisper" => "memuat model Whisper…",
        "notice.unpaired" => "Kacamata belum dipasangkan. Pasangkan lewat menu Kacamata (HP atau komputer).",
        "error.chatFailed" => "Maaf, Sora gagal menjawab. Coba kirim lagi.",
        "notice.board_error" => return detail.to_string(),
        _ => return code.to_string(),
    }
    .to_string()
}

#[cfg(test)]
mod code_tests {
    use super::code_text;

    #[test]
    fn codes_show_their_indonesian_text_and_other_text_is_kept() {
        assert_eq!(code_text("activity.web_search"), "Mencari di web…");
        assert_eq!(code_text("notice.board_error|a|b"), "a|b");
        assert_eq!(code_text("error.chatFailed"), "Maaf, Sora gagal menjawab. Coba kirim lagi.");
        assert_eq!(code_text("halo | dunia"), "halo | dunia");
    }
}
