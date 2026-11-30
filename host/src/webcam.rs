//! The computer's own camera (any brand, any OS: nokhwa picks V4L2, Media Foundation or AVFoundation), as a JPEG.
use nokhwa::pixel_format::RgbFormat;
use nokhwa::utils::{RequestedFormat, RequestedFormatType};

/// One photo from the first camera listed (the one `devices` shows, which need not be index 0: /dev/video2…).
/// Errs (no hang) when there is none or another app holds it.
pub fn capture() -> Result<Vec<u8>, String> {
    let fmt = RequestedFormat::new::<RgbFormat>(RequestedFormatType::AbsoluteHighestResolution);
    let first = nokhwa::query(nokhwa::utils::ApiBackend::Auto).ok().and_then(|c| c.first().map(|i| i.index().clone()));
    let mut cam = nokhwa::Camera::new(first.ok_or("tidak ada webcam")?, fmt).map_err(|e| format!("webcam tidak bisa dibuka: {e}"))?;
    cam.open_stream().map_err(|e| format!("webcam sedang dipakai aplikasi lain atau tidak bisa dipakai: {e}"))?;
    // the first frames come before auto-exposure settles (dark or green): keep the fifth
    let mut frame = None;
    for _ in 0..5 {
        frame = Some(cam.frame().map_err(|e| format!("webcam tidak memberi gambar: {e}"))?);
    }
    let _ = cam.stop_stream();
    let img = frame.ok_or("webcam tidak memberi gambar")?.decode_image::<RgbFormat>().map_err(|e| format!("gambar webcam rusak: {e}"))?;
    let mut jpeg = Vec::new();
    image::codecs::jpeg::JpegEncoder::new_with_quality(&mut jpeg, 85).encode_image(&img).map_err(|e| format!("JPEG: {e}"))?;
    Ok(jpeg)
}

#[cfg(test)]
mod tests {
    /// Real hardware: `cargo test -p sora-host --lib webcam -- --ignored` on a computer with a camera.
    #[test]
    #[ignore]
    fn capture_gives_a_jpeg() {
        let j = super::capture().unwrap();
        assert_eq!(&j[..2], &[0xff, 0xd8]);
        eprintln!("{} bytes", j.len());
    }
}
