//! Pairing mode: read the phone's QR with the camera, join that WiFi and claim the glasses for the
//! account. Runs on the engine thread (internal-RAM stack), which is allowed to write NVS.
use crate::engine::NVS_NS;
use crate::led::{self, Led};
use crate::net::EspHttp;
use crate::{camera, now_us, send, Board, Tx};
use esp_idf_svc::nvs::{EspDefaultNvsPartition, EspNvs};
use protocol::{Response, WifiStatus};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use yui_core::pairing::{parse_qr, Qr, SERVER};
use yui_core::Http;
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
        let (ngrids, text, dec) = scan_qr(f.data(), w, h);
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
        let preview = last_thumb.elapsed() >= Duration::from_millis(500) && crate::phone::device().is_some();
        if preview {
            last_thumb = Instant::now();
            thumbnail(f.data(), w, h, &mut thumb);
        }
        drop(f); // the camera's only frame buffer: free it before the ~100 ms send
        if preview {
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
        log(format!("QR terbaca: WiFi {}", qr.ssid));
        status("wifi", &format!("QR terbaca, menyambung WiFi {}…", qr.ssid));
        match claim(board, &qr) {
            Ok(token) => {
                if let Err(e) = store(nvs, &qr, &token) {
                    log(format!("gagal menyimpan: {e}"));
                    status("gagal", &format!("Gagal menyimpan: {e}"));
                    failed = Some((text, Instant::now()));
                    continue;
                }
                log("kacamata terpasang ke akun, mulai ulang".into());
                status("berhasil", "Berhasil! Kacamata terpasang ke akun, memulai ulang…");
                led::set(Led::On);
                std::thread::sleep(Duration::from_millis(200)); // let the log and LED frame go out
                unsafe { esp_idf_svc::sys::esp_restart() }
            }
            Err((state, e)) => {
                status(state, &e);
                log(e);
                failed = Some((text, Instant::now()));
            }
        }
    }
}

/// Finds and decodes a QR: (grids found, text, decode status). Runs on its own short-lived thread
/// with a PSRAM stack: rqrr's decode alone has a ~26 KB stack frame and overflowed the engine thread's
/// 24 KB (heap corruption, crash in the GDMA ISR); 48 KB overflowed too. This code must never touch flash/NVS.
fn scan_qr(px: &[u8], w: usize, h: usize) -> (usize, Option<String>, String) {
    let work = move || {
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
    };
    std::thread::scope(|s| {
        let _ = ThreadSpawnConfiguration {
            name: Some(c"qrscan"), // so a stack overflow report names this task
            stack_alloc_caps: MallocCap::Spiram | MallocCap::Cap8bit,
            ..Default::default()
        }
        .set();
        // Measured 2026-11-19: a real QR decode used ~71 KB of this stack (24,784 B of 96 KB left).
        let h = std::thread::Builder::new().stack_size(96 * 1024).spawn_scoped(s, work);
        let _ = ThreadSpawnConfiguration::default().set();
        match h {
            Ok(h) => h.join().unwrap_or_else(|_| (0, None, "thread QR panik".into())),
            Err(e) => (0, None, format!("thread QR gagal: {e}")),
        }
    })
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

/// Pairing progress for the phone's pairing screen, as `{"t":"pair","s":<state>,"m":<message>}`.
/// States: wifi, wifi_gagal, server, ditolak, gagal, berhasil. Never put the WiFi password in it.
fn status(s: &str, m: &str) {
    // send_line isn't serialized against other senders; safe here only because unpaired glasses make no phone calls
    let _ = crate::phone::send_line(&serde_json::json!({"t": "pair", "s": s, "m": m}).to_string());
}

/// Joins the QR's WiFi and claims the glasses; the device token on success, (status state, reason) otherwise.
fn claim(board: &Arc<Mutex<Board>>, qr: &Qr) -> Result<String, (&'static str, String)> {
    match board.lock().unwrap().wifi_connect(&qr.ssid, &qr.password) {
        WifiStatus::Connected { .. } => {}
        WifiStatus::Failed(e) => return Err(("wifi_gagal", format!("WiFi {} gagal: {e}", qr.ssid))),
        other => return Err(("wifi_gagal", format!("WiFi {} gagal: {other:?}", qr.ssid))),
    }
    status("server", "WiFi tersambung, menghubungi server…");
    let body = serde_json::json!({"code": qr.code, "device_id": device_id()}).to_string();
    let (code, resp) = EspHttp
        .send("POST", &format!("{SERVER}/devices/claim"), &[("Content-Type", "application/json")], body.as_bytes())
        .map_err(|e| ("gagal", format!("server tidak terjangkau: {e}")))?;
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
