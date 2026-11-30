//! `sora_core::Http` on the ESP-IDF HTTP client (mbedTLS with the built-in CA bundle).
use esp_idf_svc::http::client::{Configuration, EspHttpConnection};
use esp_idf_svc::http::Method;
use std::time::Duration;

/// shortcut: a fresh connection (and TLS handshake, ~0.5 s) per request; keep connections per host
/// alive if latency on the glasses matters more than the extra ~40 KB of RAM per session.
pub struct EspHttp;

fn connect() -> Result<EspHttpConnection, String> {
    EspHttpConnection::new(&Configuration {
        buffer_size: Some(4096),
        buffer_size_tx: Some(2048),
        timeout: Some(Duration::from_secs(60)),
        crt_bundle_attach: Some(esp_idf_svc::sys::esp_crt_bundle_attach),
        ..Default::default()
    })
    .map_err(|e| format!("http: {e} {}", diag()))
}

fn start(c: &mut EspHttpConnection, method: &str, url: &str, headers: &[(&str, &str)], body: &[u8]) -> Result<u16, String> {
    let len = body.len().to_string();
    let mut h: Vec<(&str, &str)> = headers.to_vec();
    let m = if method == "GET" { Method::Get } else { Method::Post };
    if m == Method::Post {
        h.push(("Content-Length", &len));
    }
    c.initiate_request(m, url, &h).map_err(|e| format!("{url}: {e} {}", diag()))?;
    let mut off = 0;
    while off < body.len() {
        off += c.write(&body[off..]).map_err(|e| format!("{url}: kirim: {e} [{off}/{} B] {}", body.len(), diag()))?;
    }
    c.initiate_response().map_err(|e| format!("{url}: {e} {}", diag()))?;
    Ok(c.status())
}

impl sora_core::Http for EspHttp {
    fn send(&self, method: &str, url: &str, headers: &[(&str, &str)], body: &[u8]) -> Result<(u16, Vec<u8>), String> {
        let mut c = connect()?;
        let status = start(&mut c, method, url, headers, body)?;
        let mut out = Vec::new();
        let mut buf = [0u8; 2048];
        loop {
            let n = c.read(&mut buf).map_err(|e| format!("{url}: baca: {e}"))?;
            if n == 0 {
                break;
            }
            out.extend_from_slice(&buf[..n]);
        }
        Ok((status, out))
    }

    fn stream_lines(&self, url: &str, headers: &[(&str, &str)], body: &[u8], line: &mut dyn FnMut(&str) -> bool) -> Result<u16, String> {
        let mut c = connect()?;
        let status = start(&mut c, "POST", url, headers, body)?;
        let (mut pending, mut buf) = (Vec::new(), [0u8; 2048]);
        loop {
            let n = c.read(&mut buf).map_err(|e| format!("{url}: baca: {e}"))?;
            if n == 0 {
                break;
            }
            pending.extend_from_slice(&buf[..n]);
            while let Some(i) = pending.iter().position(|&b| b == b'\n') {
                let l: Vec<u8> = pending.drain(..=i).collect();
                if !line(String::from_utf8_lossy(&l).trim_end()) {
                    return Ok(status);
                }
            }
        }
        if !pending.is_empty() {
            line(String::from_utf8_lossy(&pending).trim_end());
        }
        Ok(status)
    }
}

// ESP-IDF logs go nowhere (CONFIG_ESP_CONSOLE_NONE): keep their tail to attach to HTTP errors (found the
// internal-RAM exhaustion behind the STT upload ESP_FAIL).
static IDF_LOG: std::sync::Mutex<String> = std::sync::Mutex::new(String::new());

unsafe extern "C" {
    fn vsnprintf(buf: *mut core::ffi::c_char, n: usize, fmt: *const core::ffi::c_char, ap: esp_idf_svc::sys::va_list) -> core::ffi::c_int;
}

unsafe extern "C" fn capture(fmt: *const core::ffi::c_char, ap: esp_idf_svc::sys::va_list) -> core::ffi::c_int {
    let mut b = [0u8; 200];
    let n = vsnprintf(b.as_mut_ptr() as _, b.len(), fmt, ap);
    let len = b.iter().position(|&c| c == 0).unwrap_or(b.len());
    if let Ok(mut s) = IDF_LOG.try_lock() {
        s.push_str(&String::from_utf8_lossy(&b[..len]));
        while s.len() > 800 {
            let cut = s.char_indices().nth(100).map_or(s.len(), |(i, _)| i);
            s.drain(..cut);
        }
    }
    n
}

pub fn capture_idf_log() {
    unsafe { esp_idf_svc::sys::esp_log_set_vprintf(Some(capture)) };
}

pub fn diag() -> String {
    use esp_idf_svc::sys::*;
    let (free, big) = unsafe { (heap_caps_get_free_size(MALLOC_CAP_INTERNAL), heap_caps_get_largest_free_block(MALLOC_CAP_INTERNAL)) };
    let mut ap: wifi_ap_record_t = Default::default();
    let rssi = if unsafe { esp_wifi_sta_get_ap_info(&mut ap) } == 0 { ap.rssi as i32 } else { 0 };
    let log = IDF_LOG.lock().map(|mut s| std::mem::take(&mut *s)).unwrap_or_default();
    format!("heap {free} max {big} rssi {rssi} log: {}", log.replace('\n', " | "))
}
