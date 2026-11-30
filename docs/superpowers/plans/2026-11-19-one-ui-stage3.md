# Satu UI — Tahap 3 (kemampuan perangkat) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans. Steps use checkbox (`- [ ]`) syntax.

**Goal:** Tidak ada fitur yang menganggap perangkat keras ada: mic, speaker, kamera, Bluetooth, lokasi dicek dulu di setiap perangkat (ribuan model laptop/HP), statusnya tampil di satu halaman "Perangkat & izin", dan fitur menyesuaikan.

**Architecture:** Rust desktop (`host/src/devices.rs`) mengenumerasi perangkat audio (`cpal`) dan kamera (`nokhwa`) secara berkala dan melaporkannya lewat `UiView`. Audio desktop memakai `cpal` (resample linear ke 16 kHz masuk / dari 24 kHz keluar) menggantikan `arecord`/`aplay`. Tool kamera di core bertanya ke `Host::camera_sources()` sehingga tool hanya ditawarkan bila ada kamera, dengan argumen `sumber` bila ada dua. Dart: `Capability` + status per kemampuan dari engine; halaman Izin menjadi "Perangkat & izin" untuk semua platform.

**Tech Stack:** cpal 0.15, nokhwa 0.10 (`input-native`), image (JPEG), Flutter.

**Spec:** `docs/superpowers/specs/2026-11-19-one-ui-design.md` ("Kemampuan perangkat").

## Global Constraints

- Tidak ada nama perangkat atau model tertentu di kode; semua dari enumerasi.
- Status kemampuan: `absent`, `off`, `needsPermission`, `denied`, `ready`.
- Foto desktop: kamera kacamata bila tersambung, webcam bila tidak; `sumber: "webcam"` hanya bila keduanya ada.
- Linux tetap didukung; Android tidak berubah perilakunya; tidak ada fitur hilang.

## Review Focus

- Laptop tanpa mic: hub tidak crash, home bilang mic tidak ada, chat/kacamata tetap jalan.
- Webcam dicabut saat app jalan: status berubah ≤ 5 s, tool kamera tidak menawarkan webcam lagi.
- Mic default hanya mendukung 44.1/48 kHz stereo: tetap jadi 16 kHz mono yang benar (resample + downmix).
- Tanpa speaker: TTS tidak dicoba, balasan tetap teks.
- Webcam sedang dipakai aplikasi lain: foto gagal dengan pesan jelas, bukan hang.

---

### Task 1: Enumerasi perangkat desktop

**Files:** Create `host/src/devices.rs`; Modify `host/src/lib.rs`, `host/Cargo.toml`, `host/src/hub.rs`, `app/native/hub/src/signals/mod.rs`, `app/native/hub/src/desktop.rs`

**Interfaces:** Produces `pub struct Devices { pub mics: Vec<String>, pub speakers: Vec<String>, pub cameras: Vec<String> }`, `pub fn probe() -> Devices`, `pub fn watch(notify: Notify) -> Arc<Mutex<Devices>>` (thread, probe tiap 5 s). `View.devices: Devices`; `UiView.mics/speakers/cameras: Vec<String>`.

- [ ] Test `devices::tests::probe_does_not_panic` (probe di mesin CI/laptop mengembalikan struct; tidak panic tanpa perangkat).
- [ ] Implement, `cargo test -p sora-host devices`, commit `Hub: enumerate mics, speakers and cameras`.

### Task 2: Audio desktop lewat cpal

**Files:** Modify `host/src/mic.rs`, `host/src/assistant.rs` (Aplay, play_clip), Create `host/src/audio.rs`

**Interfaces:** `audio::resample(input: &[f32], from_hz: u32, to_hz: u32) -> Vec<f32>` (linear), `audio::to_mono(frames: &[f32], channels: u16) -> Vec<f32>`; `mic::spawn` sama tanda tangannya (cpal default input → 16 kHz mono i16, 100 ms per kirim); `CpalSpeaker` mengganti `Aplay` (sora_core::Speaker) dan `play_clip` memakai output yang sama.

- [ ] Tests: `resample_48k_to_16k_keeps_length_ratio` (4800 → 1600), `resample_keeps_dc` (semua 0.5 tetap 0.5), `to_mono_averages` ([1,0, 0,1] dua kanal → [0.5, 0.5]).
- [ ] Implement; tanpa perangkat input/output → `Err("tidak ada mikrofon")`/`Err("tidak ada speaker")`, bukan panic.
- [ ] Verify di laptop: wake word terdengar lewat mic laptop (log hub "🔇/🎙"), klip onboarding terdengar.
- [ ] Commit `Hub: laptop mic and speaker through cpal (any OS, any device)`.

### Task 3: Kamera: sumber dari Host, webcam desktop

**Files:** Modify `core/src/lib.rs` (Host), `core/src/tools.rs`, `host/src/assistant.rs`, `host/src/hub.rs`; Create `host/src/webcam.rs`

**Interfaces:** `Host::camera_sources(&self) -> Vec<&'static str>` default `vec!["kacamata"]`; `Host::photo_from(&self, save: Option<String>, source: &str) -> Result<Photo, String>` default `self.photo(save)`. `tools::definitions(host)`: tanpa sumber → `lihat_kamera`/`ambil_foto` tidak ada; dua sumber → param `sumber` enum. `webcam::capture() -> Result<Vec<u8>, String>` (JPEG).

- [ ] Tests (core): `camera_tools_absent_without_sources`, `sumber_param_only_with_two_sources`, `photo_from_routes_source`.
- [ ] Implement; host: sumber = kacamata bila link hidup, webcam bila `devices.cameras` tidak kosong.
- [ ] Commit `Sora: camera tools follow the cameras the device has; desktop webcam`.

### Task 4: Perangkat & izin (Dart)

**Files:** Modify `app/lib/engine.dart`, `engine_phone.dart`, `engine_desktop.dart`, `settings.dart`, `onboarding.dart`, `home.dart`; Test `app/test/engine_test.dart`

**Interfaces:** `enum CapState { absent, off, needsPermission, denied, ready }`; `class Capability { final String name; final CapState state; final String why; }`; `Engine.capabilities: List<Capability>` (urutan tampil); `Engine.permissions`/`setupSteps` diturunkan darinya (needsPermission/denied = belum). Desktop: Mikrofon/Speaker/Kamera dari `UiView`, Bluetooth dari `UniversalBle.availabilityStream`. HP: izin seperti sekarang + Bluetooth adapter off → `off`.

- [ ] Test `desktop_capabilities_from_view` (mics [] → Mikrofon absent; cameras ['x'] → Kamera ready).
- [ ] Halaman "Perangkat & izin" di drawer semua platform; home: mic `absent` → "Komputer ini tidak punya mikrofon: Sora tidak bisa mendengar di sini."
- [ ] Commit `App: one devices & permissions page; features follow the hardware`.
