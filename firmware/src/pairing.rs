//! Pairing mode: read the phone's QR with the camera, join that WiFi and claim the glasses for the
//! account. Runs on the engine thread (internal-RAM stack), which is allowed to write NVS.
use crate::engine::NVS_NS;
use crate::led::{self, Led};
use crate::net::EspHttp;
use crate::{camera, now_us, send, Board, Tx};
use esp_idf_svc::nvs::{EspDefaultNvsPartition, EspNvs};
use protocol::{Response, WifiStatus};
use std::sync::mpsc::{sync_channel, Receiver, SyncSender};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use sora_core::pairing::{parse_qr, Qr, SERVER};
use sora_core::Http;
use base64::Engine;
use esp_idf_svc::hal::task::thread::{MallocCap, ThreadSpawnConfiguration};

/// The WiFi STA MAC as `AABBCCDDEEFF`.
pub fn device_id() -> String {
    let mut m = [0u8; 6];
    unsafe { esp_idf_svc::sys::esp_read_mac(m.as_mut_ptr(), esp_idf_svc::sys::esp_mac_type_t_ESP_MAC_WIFI_STA) };
    m.iter().map(|b| format!("{b:02X}")).collect()
}

/// Scans until a claim succeeded and `dev_token` is stored, then restarts into photo mode (the camera
/// was started in scan mode at boot, see `camera::init`).
pub fn run_until_paired(board: &Arc<Mutex<Board>>, nvs: &EspDefaultNvsPartition, tx: &Tx) -> ! {
    let log = |s: String| send(tx, &Response::Log(format!("[pairing] {s}")));
    led::set(Led::Pairing);
    // WATCH stays false while unpaired, so the camera thread leaves the sensor to us.
    let cam = board.lock().unwrap().cam_ok;
    camera::standby(false);
    // The same QR stays in view: after a failure, wait before trying it again.
    let mut failed: Option<(String, Instant)> = None;
    let mut timed = 0;
    let (mut last_scan, mut no_frame) = (Instant::now(), 0u32);
    // The camera's view for the phone's pairing screen (aiming); buffers made once, a frame allocates nothing.
    let (mut thumb, mut line, mut last_thumb) = (vec![0u8; TW * TH], String::with_capacity(6600), Instant::now());
    let qr = qr_worker();
    let mut gray = Vec::new(); // the frame's copy for the QR worker, handed back and reused
    loop {
        std::thread::sleep(Duration::from_millis(300));
        if !cam {
            continue; // shortcut: no camera, no pairing; nothing else to do until it is repaired
        }
        let Some(f) = camera::capture() else {
            no_frame += 1;
            if no_frame == 10 {
                send(tx, &Response::Log("[scan] kamera tidak memberi frame (10x berturut-turut)".into()));
            }
            continue;
        };
        no_frame = 0;
        let (w, h, t0) = (f.width() as usize, f.height() as usize, now_us());
        gray.clear();
        gray.extend_from_slice(f.data());
        let (ngrids, text, dec) = match &qr {
            Some((job, res)) if job.send((std::mem::take(&mut gray), w, h)).is_ok() => match res.recv() {
                Ok((g, r)) => {
                    gray = g;
                    r
                }
                Err(_) => (0, None, "thread QR mati".into()),
            },
            _ => (0, None, "thread QR tidak jalan".into()),
        };
        if last_scan.elapsed() >= Duration::from_secs(2) {
            last_scan = Instant::now();
            let (mut n, mut sum, mut sq) = (0f32, 0f32, 0f32);
            for &p in f.data().iter().step_by(4) {
                let p = p as f32;
                n += 1.0;
                sum += p;
                sq += p * p;
            }
            let mean = sum / n.max(1.0);
            let sd = (sq / n.max(1.0) - mean * mean).max(0.0).sqrt();
            send(tx, &Response::Log(format!("[scan] frame {w}x{h}, terang rata2 {mean:.0}, kontras {sd:.0}, grid QR {ngrids}, decode {dec}")));
        }
        let (phone, usb) = (crate::phone::device().is_some(), crate::engine::host_alive());
        let preview = last_thumb.elapsed() >= Duration::from_millis(500) && (phone || usb);
        if preview {
            last_thumb = Instant::now();
            thumbnail(f.data(), w, h, &mut thumb);
        }
        drop(f); // the camera's only frame buffer: free it before the ~100 ms send
        if preview && usb {
            send(tx, &Response::Scan { w: TW as u16, h: TH as u16, px: thumb.clone() });
        }
        if preview && phone {
            line.clear();
            line.push_str(&format!(r#"{{"t":"scan","w":{TW},"h":{TH},"px":""#));
            base64::engine::general_purpose::STANDARD.encode_string(&thumb, &mut line);
            line.push_str("\"}");
            // send_line isn't serialized against other senders; safe here only because unpaired glasses make no phone calls
            let _ = crate::phone::send_line(&line);
        }
        if timed < 3 {
            timed += 1;
            log(format!("pindai {w}x{h}: {} ms", (now_us() - t0) / 1000));
        }
        let Some(text) = text else { continue };
        if failed.as_ref().is_some_and(|(t, at)| *t == text && at.elapsed() < Duration::from_secs(15)) {
            continue;
        }
        let Some(qr) = parse_qr(&text) else {
            log("QR terbaca, tapi bukan QR pairing".into());
            failed = Some((text, Instant::now()));
            continue;
        };
        log(format!("QR terbaca: WiFi {} (password {} karakter)", qr.ssid, qr.password.chars().count()));
        status(tx, "wifi", &format!("QR terbaca, menyambung WiFi {} (Bluetooth diputus sebentar)…", qr.ssid));
        std::thread::sleep(Duration::from_millis(300)); // let the status reach the phone first
        phone_link(false);
        match claim(board, &qr, &log) {
            Ok(token) => {
                if let Err(e) = store(nvs, &qr, &token) {
                    log(format!("gagal menyimpan: {e}"));
                    status(tx, "gagal", &format!("Gagal menyimpan: {e}"));
                    failed = Some((text, Instant::now()));
                    continue;
                }
                log("kacamata terpasang ke akun, mulai ulang".into());
                status(tx, "berhasil", "Berhasil! Kacamata terpasang ke akun, memulai ulang…");
                led::set(Led::On);
                std::thread::sleep(Duration::from_millis(200)); // let the log and LED frame go out
                unsafe { esp_idf_svc::sys::esp_restart() }
            }
            Err((state, e)) => {
                phone_link(true);
                status(tx, state, &e);
                log(e);
                failed = Some((text, Instant::now()));
            }
        }
    }
}

type QrResult = (usize, Option<String>, String);

/// One long-lived QR thread: every spawn+join leaked ~160 B of internal RAM (measured; 450 of them,
/// ~6 min of scanning, took 135 KB free down to 62 KB, and WiFi start then left 4 KB). Send it (gray frame, w, h); it
/// sends the frame back with the result. Its stack is in PSRAM: rqrr's decode alone has a ~26 KB
/// frame and overflowed the engine thread's 24 KB; a real QR decode measured ~71 KB used.
/// This code must never touch flash/NVS.
fn qr_worker() -> Option<(SyncSender<(Vec<u8>, usize, usize)>, Receiver<(Vec<u8>, QrResult)>)> {
    let (job_tx, job_rx) = sync_channel::<(Vec<u8>, usize, usize)>(0);
    let (res_tx, res_rx) = sync_channel(0);
    let _ = ThreadSpawnConfiguration {
        name: Some(c"qrscan"), // so a stack overflow report names this task
        stack_alloc_caps: MallocCap::Spiram | MallocCap::Cap8bit,
        ..Default::default()
    }
    .set();
    let h = std::thread::Builder::new().stack_size(96 * 1024).spawn(move || {
        let mut tmp = Vec::new();
        for (mut px, w, h) in job_rx {
            let mut r = scan_qr(&px, w, h);
            if r.0 > 0 && r.1.is_none() {
                // A QR is there but too blurred for rqrr: retry sharpened (on 17 frames of the phone's QR
                // that rqrr could not read, this decoded 16; the earlier test frames still decode).
                sharpen(&mut px, &mut tmp, w, h, 6);
                let r2 = scan_qr(&px, w, h);
                if r2.1.is_some() {
                    r = (r2.0, r2.1, format!("{} (dipertajam)", r2.2));
                }
            }
            if res_tx.send((px, r)).is_err() {
                break;
            }
        }
    });
    let _ = ThreadSpawnConfiguration::default().set();
    h.ok().map(|_| (job_tx, res_rx))
}

/// Unsharp mask in place: p + 1.5 * (p - box blur of radius `r`); `tmp` is scratch, reused.
fn sharpen(px: &mut [u8], tmp: &mut Vec<u8>, w: usize, h: usize, r: usize) {
    tmp.resize(px.len(), 0);
    let n = (2 * r + 1) as u32;
    for y in 0..h {
        let row = &px[y * w..(y + 1) * w];
        let at = |x: isize| row[x.clamp(0, w as isize - 1) as usize] as u32;
        let mut sum: u32 = (-(r as isize)..=r as isize).map(at).sum();
        for x in 0..w {
            tmp[y * w + x] = (sum / n) as u8;
            sum = sum + at((x + r + 1) as isize) - at(x as isize - r as isize);
        }
    }
    for x in 0..w {
        let col = |y: isize| tmp[y.clamp(0, h as isize - 1) as usize * w + x] as u32;
        let mut sum: u32 = (-(r as isize)..=r as isize).map(col).sum();
        for y in 0..h {
            let (p, blur) = (px[y * w + x] as i32, (sum / n) as i32);
            px[y * w + x] = (p + 3 * (p - blur) / 2).clamp(0, 255) as u8;
            sum = sum + col((y + r + 1) as isize) - col(y as isize - r as isize);
        }
    }
}

/// Finds and decodes a QR: (grids found, text, decode status).
fn scan_qr(px: &[u8], w: usize, h: usize) -> QrResult {
    let mut img = rqrr::PreparedImage::prepare_from_greyscale(w, h, |x, y| px[y * w + x]);
    let grids = img.detect_grids();
    let (mut text, mut dec) = (None, String::from("-"));
    for g in &grids {
        match g.decode() {
            Ok((_, t)) => {
                dec = format!("ok, {} byte", t.len()); // length only: the payload holds the WiFi password
                text = Some(t);
                break;
            }
            Err(e) => dec = format!("gagal: {e}"),
        }
    }
    (grids.len(), text, dec)
}

/// Size of the scan thumbnail sent to the phone.
const TW: usize = 80;
const TH: usize = 60;

/// Box-averages a `w`x`h` gray frame down to `TW`x`TH`.
fn thumbnail(px: &[u8], w: usize, h: usize, out: &mut [u8]) {
    let (bw, bh) = (w / TW, h / TH);
    for ty in 0..TH {
        for tx in 0..TW {
            let mut sum = 0u32;
            for y in ty * bh..(ty + 1) * bh {
                let row = y * w + tx * bw;
                sum += px[row..row + bw].iter().map(|&p| p as u32).sum::<u32>();
            }
            out[ty * TW + tx] = (sum / (bw * bh).max(1) as u32) as u8;
        }
    }
}

/// Phone link off (on = false) or back on while joining WiFi and claiming. Measured 2026-11-19: with the phone's BLE
/// connection up, 5/5 HTTPS requests failed after 18-30 s; dropped, 5/5 succeeded in 0.5-3 s. A later claim with the link
/// dropped still failed once, so BLE as the cause is belum terbukti; dropping it costs nothing here.
fn phone_link(on: bool) {
    use std::sync::atomic::Ordering;
    crate::BEACON.store(on, Ordering::Relaxed);
    let server = esp32_nimble::BLEDevice::take().get_server();
    server.advertise_on_disconnect(on);
    if on {
        // the phone shows failures only once it is back: give it a moment to reconnect
        let t = Instant::now();
        while server.connected_count() == 0 && t.elapsed() < Duration::from_secs(15) {
            std::thread::sleep(Duration::from_millis(250));
        }
        return;
    }
    let hs: Vec<u16> = server.connections().map(|c| c.conn_handle()).collect();
    for h in hs {
        let _ = server.disconnect(h);
    }
    std::thread::sleep(Duration::from_secs(1));
}

/// Pairing progress for the pairing screen: to the computer over USB, to the phone as `{"t":"pair","s":<state>,"m":<message>}`.
/// States: wifi, wifi_gagal, server, ditolak, gagal, berhasil. Never put the WiFi password in it.
fn status(tx: &Tx, s: &str, m: &str) {
    send(tx, &Response::PairStatus { state: s.into(), text: m.into() });
    // send_line isn't serialized against other senders; safe here only because unpaired glasses make no phone calls
    let _ = crate::phone::send_line(&serde_json::json!({"t": "pair", "s": s, "m": m}).to_string());
}

/// Joins the QR's WiFi and claims the glasses; the device token on success, (status state, reason) otherwise.
fn claim(board: &Arc<Mutex<Board>>, qr: &Qr, log: &dyn Fn(String)) -> Result<String, (&'static str, String)> {
    let t = Instant::now();
    let w = board.lock().unwrap().wifi_connect(&qr.ssid, &qr.password);
    log(format!("wifi_connect {} ms", t.elapsed().as_millis()));
    match w {
        WifiStatus::Connected { .. } => {}
        WifiStatus::Failed(e) => return Err(("wifi_gagal", format!("WiFi {} gagal: {e}", qr.ssid))),
        other => return Err(("wifi_gagal", format!("WiFi {} gagal: {other:?}", qr.ssid))),
    }
    let body = serde_json::json!({"code": qr.code, "device_id": device_id()}).to_string();
    let t = Instant::now();
    // shortcut: retried for up to 3 min. Right after joining WiFi, TLS handshakes here failed (-0x7280) for minutes
    // and then worked; why is belum terbukti. The failures are in the handshake, before the code is sent.
    let mut n = 0;
    let r = loop {
        n += 1;
        let a = Instant::now();
        let r = EspHttp.send("POST", &format!("{SERVER}/devices/claim"), &[("Content-Type", "application/json")], body.as_bytes());
        log(format!("klaim #{n} {} ms (+{} s sejak WiFi): {}", a.elapsed().as_millis(), t.elapsed().as_secs(), if r.is_ok() { "ok" } else { "gagal" }));
        if r.is_ok() || t.elapsed() > Duration::from_secs(180) {
            break r;
        }
        std::thread::sleep(Duration::from_secs(5));
    };
    let (code, resp) = r.map_err(|e| ("gagal", format!("server tidak terjangkau: {e}")))?;
    let v: serde_json::Value = serde_json::from_slice(&resp).unwrap_or_default();
    match (code, v["token"].as_str(), v["error"].as_str()) {
        (200, Some(t), _) => Ok(t.to_string()),
        (_, _, Some(e)) => Err(("ditolak", format!("klaim ditolak ({code}): {e}"))),
        _ => Err(("gagal", format!("klaim gagal: HTTP {code}"))),
    }
}

fn store(nvs: &EspDefaultNvsPartition, qr: &Qr, token: &str) -> Result<(), String> {
    let n = EspNvs::new(nvs.clone(), NVS_NS, true).map_err(|e| e.to_string())?;
    // dev_token last: it is what marks the glasses as paired.
    for (k, v) in [("wifi_ssid", qr.ssid.as_str()), ("wifi_pass", &qr.password), ("dev_token", token)] {
        n.set_str(k, v).map_err(|e| format!("NVS {k}: {e}"))?;
    }
    Ok(())
}

/// Unpaired from the account: forget WiFi and token, then start over in pairing mode.
pub fn forget(nvs: &EspDefaultNvsPartition) -> ! {
    if let Ok(n) = EspNvs::new(nvs.clone(), NVS_NS, true) {
        for k in ["dev_token", "wifi_ssid", "wifi_pass"] {
            let _ = n.remove(k);
        }
    }
    unsafe { esp_idf_svc::sys::esp_restart() }
}

/// HTTP status of `GET /devices/me`: 410 means the account unpaired these glasses.
pub fn check(token: &str) -> Result<u16, String> {
    EspHttp.send("GET", &format!("{SERVER}/devices/me"), &[("Authorization", &format!("Bearer {token}"))], &[]).map(|(s, _)| s)
}
