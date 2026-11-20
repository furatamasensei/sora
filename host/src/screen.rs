//! A screenshot of this computer's screen through the xdg-desktop-portal (GNOME asks the user once),
//! re-encoded as JPEG: what the model reads when asked about something on the laptop screen.
#[cfg(target_os = "linux")]
use std::path::PathBuf;

/// One full-screen capture as JPEG. The message is short so the assistant can repeat it.
#[cfg(not(target_os = "linux"))]
pub fn capture() -> Result<Vec<u8>, String> {
    Err("tangkapan layar belum didukung di sistem ini".into())
}

#[cfg(target_os = "linux")]
pub fn capture() -> Result<Vec<u8>, String> {
    let rt = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .map_err(|e| format!("tangkapan layar gagal disiapkan: {e}"))?;
    let uri = rt.block_on(async {
        // A denied/closed dialog ends the request with Cancelled; nothing to read then.
        let shot = tokio::time::timeout(
            std::time::Duration::from_secs(30),
            ashpd::desktop::screenshot::Screenshot::request().interactive(false).modal(true).send(),
        )
        .await
        .map_err(|_| "izin tangkapan layar tidak dijawab".to_string())?
        .map_err(portal_err)?
        .response()
        .map_err(portal_err)?;
        Ok::<String, String>(shot.uri().as_str().to_string())
    })?;
    let path = path_of(&uri)?;
    let png = std::fs::read(&path);
    // The portal's PNG is a full-screen image in /tmp: it must not stay on disk (also when the read failed).
    let _ = std::fs::remove_file(&path);
    png_to_jpeg(&png.map_err(|e| format!("berkas tangkapan layar tidak terbaca: {e}"))?)
}

/// A portal failure, said in one short line.
#[cfg(target_os = "linux")]
fn portal_err(e: ashpd::Error) -> String {
    match e {
        ashpd::Error::Response(ashpd::desktop::ResponseError::Cancelled) => "izin tangkapan layar ditolak",
        ashpd::Error::PortalNotFound(_) | ashpd::Error::Zbus(_) => "portal tangkapan layar tidak tersedia",
        _ => "tangkapan layar gagal",
    }
    .into()
}

/// `file:///home/x/Screenshot%20from%20….png` → `/home/x/Screenshot from ….png` (GNOME percent-encodes spaces).
#[cfg(target_os = "linux")]
fn path_of(uri: &str) -> Result<PathBuf, String> {
    let rest = uri.strip_prefix("file://").ok_or("portal tangkapan layar tidak memberi berkas")?;
    let b = rest.as_bytes();
    let mut out = Vec::with_capacity(b.len());
    let mut i = 0;
    while i < b.len() {
        if b[i] == b'%' && i + 2 < b.len() {
            if let Some(hex) = std::str::from_utf8(&b[i + 1..i + 3]).ok().and_then(|h| u8::from_str_radix(h, 16).ok()) {
                out.push(hex);
                i += 3;
                continue;
            }
        }
        out.push(b[i]);
        i += 1;
    }
    Ok(PathBuf::from(String::from_utf8_lossy(&out).into_owned()))
}

/// The portal hands back PNG; the model gets JPEG (same quality as the webcam path).
#[cfg_attr(not(target_os = "linux"), allow(dead_code))] // tested everywhere, only used by capture() on Linux
fn png_to_jpeg(png: &[u8]) -> Result<Vec<u8>, String> {
    let img = image::load_from_memory(png).map_err(|e| format!("tangkapan layar tidak bisa dibaca: {e}"))?;
    let mut jpeg = Vec::new();
    image::codecs::jpeg::JpegEncoder::new_with_quality(&mut jpeg, 85).encode_image(&img).map_err(|e| format!("JPEG: {e}"))?;
    Ok(jpeg)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// 2x2 red/green PNG, generated once and embedded so the test needs no desktop portal.
    const PNG: &[u8] = &[
        0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d, 0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x02,
        0x08, 0x02, 0x00, 0x00, 0x00, 0xfd, 0xd4, 0x9a, 0x73, 0x00, 0x00, 0x00, 0x11, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9c, 0x63, 0xf8, 0xcf, 0xc0, 0xc0, 0xf0,
        0x1f, 0x8c, 0x80, 0x18, 0x00, 0x1d, 0xf0, 0x03, 0xfd, 0xd3, 0xd0, 0x7d, 0x26, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82,
    ];

    #[test]
    fn png_becomes_a_jpeg() {
        let j = png_to_jpeg(PNG).unwrap();
        assert_eq!(&j[..2], &[0xff, 0xd8]);
        assert!(png_to_jpeg(b"not a png").is_err());
    }

    #[test]
    #[cfg(target_os = "linux")]
    fn portal_uri_becomes_a_path() {
        assert_eq!(path_of("file:///home/u/.cache/Screenshot%20from%202026.png").unwrap().to_str().unwrap(), "/home/u/.cache/Screenshot from 2026.png");
        assert_eq!(path_of("file:///tmp/a.png").unwrap().to_str().unwrap(), "/tmp/a.png");
        assert!(path_of("https://x/a.png").is_err());
        assert!(path_of("file:///tmp/100%.png").is_ok()); // a stray % must not panic
    }
}
