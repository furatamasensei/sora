//! Wire protocol shared by the ESP32-S3 firmware and the desktop app.
//! Frame = COBS( postcard(msg) ++ crc16_le ) ++ 0x00
#![no_std]
extern crate alloc;

use alloc::{string::String, vec::Vec};
use serde::{Deserialize, Serialize};

/// UART baud rate used by firmware and host (CH343 and ESP32-S3 UART both handle it).
pub const BAUD: u32 = 2_000_000;
/// The glasses serve the same framed protocol over WiFi on this TCP port (besides USB).
pub const TCP_PORT: u16 = 7070;
/// Presence beacon: BLE advertisement manufacturer data = company 0xFFFF, then `BEACON_TAG`, a counter
/// that changes every second (so scanners report it even when nothing else changes), and the IPv4
/// address (0.0.0.0 = no WiFi).
pub const BEACON_TAG: u8 = b'Y';

/// Mic sample rate (Hz) of `Response::Audio`.
pub const MIC_RATE: u32 = 16_000;

const CRC: crc::Crc<u16> = crc::Crc::<u16>::new(&crc::CRC_16_IBM_SDLC);

#[derive(Serialize, Deserialize, Debug, Clone, PartialEq)]
pub enum Request {
    Ping(u32),
    GetInfo,
    /// Stream the INMP441 mic (I2S: SCK=41, WS=42, SD=14) as `Response::Audio` chunks.
    Mic(bool),
    /// Mirror the camera image horizontally (sensor setting; also applies to photos).
    CamMirror(bool),
    /// Assistant camera: sensor at UXGA, last ~3 s of full frames kept on the board (PSRAM); nothing
    /// is sent until `CamPhoto`. Off = sensor standby.
    CamWatch(bool),
    /// Remember the kept frame closest to `ago_ms` before now under `id` (no transfer yet).
    CamMark { id: u32, ago_ms: u32 },
    /// Send remembered frame `id` as `Response::Photo`; with `save`, also write it to the SD card
    /// as `/sdcard/DCIM/<save>`.
    CamPhoto { id: u32, save: Option<String> },
    /// WiFi and BLE stay for upcoming device-to-device links; WiFi starts on first use.
    WifiScan,
    WifiConnect { ssid: String, password: String },
    WifiDisconnect,
    BleScan { seconds: u8 },
    BleAdvertise(bool),
    /// Tools the connected phone offers (OpenAI function specs as a JSON array). Answer: `ExtraTools`.
    ExtraTools,
    /// Run a phone tool through the glasses (when the app is the brain). Answer: `Ok` now, then
    /// `ExtraResult` with the same `id` when the phone replies.
    ExtraCall { id: u32, name: String, args: String },
    /// The owner's voiceprint (`sora_core::voice::Voiceprint` JSON, enrolled from the glasses' mic), so the
    /// glasses on their own can check who is speaking (through a linked phone). Empty = forget it.
    SetVoiceprint(String),
    /// Reply audio for the glasses' I2S speaker: 24 kHz mono i16 little-endian, played as it arrives.
    Say(Vec<u8>),
    /// End of the reply clip: play out the DMA tail, then `Ok`.
    SayEnd,
}

#[derive(Serialize, Deserialize, Debug, Clone, Default, PartialEq)]
pub struct DeviceInfo {
    pub chip: String,
    pub fw_version: String,
    pub uptime_ms: u64,
    pub reset_reason: String,
    pub camera_sensor: Option<String>,
    pub temp_c: Option<f32>,
    pub heap_free: u32,
    pub heap_min_free: u32,
    pub psram_free: u32,
    /// Standalone assistant status ("standby: app PC aktif", "siap via WiFi …", "belum dikonfigurasi: …").
    pub assistant: String,
    /// WiFi address when connected; the app can then reach the glasses over TCP on [`TCP_PORT`].
    pub ip: Option<String>,
    /// Bluetooth address of the presence beacon, so the app tracks these glasses and not another pair.
    pub ble_mac: String,
    /// Companion phone connected over Bluetooth (its name), if any.
    pub phone: Option<String>,
    /// Latest GPS fix from the phone: (lat, lon).
    pub location: Option<(f64, f64)>,
    /// Glasses hold a device token; unpaired ones answer only `Ping` and `GetInfo`.
    pub paired: bool,
}

#[derive(Serialize, Deserialize, Debug, Clone, PartialEq)]
pub struct WifiAp {
    pub ssid: String,
    pub bssid: [u8; 6],
    pub rssi: i8,
    pub channel: u8,
    pub auth: String,
}

#[derive(Serialize, Deserialize, Debug, Clone, PartialEq)]
pub enum WifiStatus {
    Disconnected,
    Connecting,
    Connected { ip: String, gateway: String, rssi: i8 },
    Failed(String),
}

#[derive(Serialize, Deserialize, Debug, Clone, PartialEq)]
pub struct BleDevice {
    pub addr: String,
    pub name: Option<String>,
    pub rssi: i8,
}

#[derive(Serialize, Deserialize, Debug, Clone, PartialEq)]
pub enum Response {
    Pong(u32),
    Info(DeviceInfo),
    /// Mic samples: mono i16 little-endian at `MIC_RATE` Hz.
    Audio(Vec<u8>),
    /// BOOT button (GPIO0) changed: true = pressed.
    Button(bool),
    /// Full-resolution frame for `CamPhoto` (empty `jpeg` = no such frame); `saved` = SD result.
    Photo { id: u32, width: u16, height: u16, jpeg: Vec<u8>, saved: Option<Result<String, String>> },
    WifiScan(Vec<WifiAp>),
    Wifi(WifiStatus),
    BleScan(Vec<BleDevice>),
    BleAdvertising(bool),
    ExtraTools(String),
    ExtraResult { id: u32, ok: bool, text: String },
    Ok,
    Error(String),
    Log(String),
    /// Unpaired glasses: what the camera sees while looking for the pairing QR, `w`x`h` 8-bit gray.
    Scan { w: u16, h: u16, px: Vec<u8> },
    /// Unpaired glasses: pairing progress (state as in firmware `pairing::status`, Indonesian text).
    PairStatus { state: String, text: String },
}

/// Wrap `Response::Audio` bytes (mono i16 LE @ `MIC_RATE`) in a 44-byte WAV header.
pub fn wav(pcm: &[u8]) -> Vec<u8> {
    let len = pcm.len() as u32;
    let mut w = Vec::with_capacity(44 + pcm.len());
    for part in [&b"RIFF"[..], &(36 + len).to_le_bytes(), b"WAVEfmt ", &16u32.to_le_bytes(), &1u16.to_le_bytes(),
        &1u16.to_le_bytes(), &MIC_RATE.to_le_bytes(), &(MIC_RATE * 2).to_le_bytes(), &2u16.to_le_bytes(),
        &16u16.to_le_bytes(), b"data", &len.to_le_bytes(), pcm]
    {
        w.extend_from_slice(part);
    }
    w
}

/// Encode a message into one wire frame, including the trailing 0x00 delimiter.
pub fn encode<T: Serialize>(msg: &T) -> Vec<u8> {
    let mut raw = postcard::to_allocvec(msg).expect("postcard serialize to Vec cannot fail");
    let crc = CRC.checksum(&raw);
    raw.extend_from_slice(&crc.to_le_bytes());
    let mut out = cobs::encode_vec(&raw);
    out.push(0);
    out
}

/// Decode one frame (bytes between delimiters, delimiter excluded). None on corruption.
pub fn decode<T: for<'de> Deserialize<'de>>(frame: &[u8]) -> Option<T> {
    let mut buf = Vec::from(frame);
    let n = cobs::decode_in_place(&mut buf).ok()?;
    if n < 2 {
        return None;
    }
    let (body, crc) = buf[..n].split_at(n - 2);
    if CRC.checksum(body) != u16::from_le_bytes([crc[0], crc[1]]) {
        return None;
    }
    postcard::from_bytes(body).ok()
}

/// Splits an incoming byte stream into frames. Feed bytes, get complete messages back.
#[derive(Default)]
pub struct Deframer {
    buf: Vec<u8>,
}

impl Deframer {
    /// Max frame we accept; a UXGA photo (~150 KB) stays well under this.
    pub const MAX: usize = 1024 * 1024;

    pub fn push<T: for<'de> Deserialize<'de>>(&mut self, bytes: &[u8], mut out: impl FnMut(Option<T>)) {
        for &b in bytes {
            if b == 0 {
                if !self.buf.is_empty() {
                    out(decode(&self.buf));
                    self.buf.clear();
                }
            } else if self.buf.len() < Self::MAX {
                self.buf.push(b);
            } else {
                self.buf.clear(); // oversized garbage: drop and resync on next delimiter
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use alloc::vec;

    #[test]
    fn roundtrip_and_corruption() {
        let msg = Response::Audio(vec![0, 1, 0, 255, 0]);
        let wire = encode(&msg);
        assert_eq!(*wire.last().unwrap(), 0);
        assert!(!wire[..wire.len() - 1].contains(&0));

        // garbage + boot-log text before the frame must not break deframing
        let mut stream = b"rst:0x1 boot log\n".to_vec();
        stream.push(0);
        stream.extend_from_slice(&wire);
        let mut got = vec![];
        let mut d = Deframer::default();
        d.push::<Response>(&stream, |m| got.push(m));
        assert_eq!(got, vec![None, Some(msg.clone())]);

        // flipped bit is rejected by CRC
        let mut bad = wire.clone();
        bad[3] ^= 0x10;
        assert_eq!(decode::<Response>(&bad[..bad.len() - 1]), None);
    }

    #[test]
    fn info_roundtrip_has_paired() {
        let msg = Response::Info(DeviceInfo { paired: true, ..Default::default() });
        assert_eq!(decode::<Response>(&encode(&msg)[..encode(&msg).len() - 1]), Some(msg));
    }

    #[test]
    fn wav_header() {
        let w = wav(&[1, 0, 2, 0]);
        assert_eq!(w.len(), 48);
        assert_eq!(&w[..4], b"RIFF");
        assert_eq!(u32::from_le_bytes([w[4], w[5], w[6], w[7]]), 40);
        assert_eq!(u32::from_le_bytes([w[24], w[25], w[26], w[27]]), MIC_RATE);
        assert_eq!(&w[44..], &[1, 0, 2, 0]);
    }
}
