//! `yui_core::Http` on the ESP-IDF HTTP client (mbedTLS with the built-in CA bundle).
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
    .map_err(|e| format!("http: {e}"))
}

fn start(c: &mut EspHttpConnection, method: &str, url: &str, headers: &[(&str, &str)], body: &[u8]) -> Result<u16, String> {
    let len = body.len().to_string();
    let mut h: Vec<(&str, &str)> = headers.to_vec();
    let m = if method == "GET" { Method::Get } else { Method::Post };
    if m == Method::Post {
        h.push(("Content-Length", &len));
    }
    c.initiate_request(m, url, &h).map_err(|e| format!("{url}: {e}"))?;
    let mut off = 0;
    while off < body.len() {
        off += c.write(&body[off..]).map_err(|e| format!("{url}: kirim: {e}"))?;
    }
    c.initiate_response().map_err(|e| format!("{url}: {e}"))?;
    Ok(c.status())
}

impl yui_core::Http for EspHttp {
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
