# Settings Sync Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Perangkat kedua mewarisi voiceprint (emb + ambang) dan "Bacakan jawaban" dari akun, jadi onboarding-nya
tidak merekam suara lagi.

**Architecture:** Server menyimpan satu blob terenkripsi (AES-256-GCM, kunci env `SETTINGS_KEY`) per `sub` di
Postgres; `GET/PUT /settings` (PUT menggabungkan kunci tingkat atas). Engine Rust (HP dan desktop) memberi tahu
Dart lewat sinyal `VoiceprintSaved` setiap voiceprint tersimpan, dan menerima voiceprint dari akun lewat perintah
`SetVoiceprint`. Dart menarik pengaturan saat boot (sebelum onboarding) dan mendorong perubahan.

**Tech Stack:** axum + tokio-postgres + `ring` (sudah ada di pohon lewat rustls), rinf signals, Flutter.

**Spec:** `docs/superpowers/specs/2026-11-20-settings-sync-design.md`

## Global Constraints

- Hanya token sesi yang boleh memanggil `/settings` (token kacamata → 401 `"login dulu"`), pakai `session_only`.
- Enkripsi AES-256-GCM, nonce 12 byte acak per tulis, blob = nonce ‖ ciphertext. Kunci: `SETTINGS_KEY` =
  base64 standar dari 32 byte; server menolak start bila kosong / bukan 32 byte.
- Isi blob JSON: `{"voiceprint": "<Voiceprint::to_json()>", "speak": bool}`.
- Konflik: yang terakhir menulis menang (per kunci, karena PUT menggabungkan).
- Izin OS tidak diwariskan; langkah izin onboarding tetap.
- Pesan error untuk pengguna dalam Bahasa Indonesia, seperti handler lain.

## Review Focus

- Desktop lama (voiceprint usang) dibuka setelah HP merekam ulang: desktop tidak boleh menimpa server dengan
  voiceprint lamanya saat boot. → Task 3: `VoiceprintSaved` hanya dikirim saat berubah, bukan nilai awal.
- Server tak terjangkau saat onboarding: onboarding jalan seperti biasa (rekam suara), tidak macet. → Task 4: tarik
  dengan timeout 5 detik, gagal = `null`.
- Voiceprint dari server dipakai lalu terkirim balik (gema). → Task 4: `unsent()` membuang nilai yang sama dengan
  yang terakhir diketahui; tes.
- Voiceprint dilupakan (Rekam ulang): jangan kirim kosong ke server. → Task 4: JSON kosong tidak di-PUT; tes.
- Isi blob di database bukan teks polos. → Task 1: tes membaca kolom mentah dan memastikan tidak memuat plaintext.

---

### Task 1: Server — tabel, kripto, `GET/PUT /settings`

**Files:**
- Modify: `server/Cargo.toml` (tambah `ring = "0.17"`; versi sama dengan yang ada di `Cargo.lock`)
- Modify: `server/migrations/001_init.sql` (tabel baru)
- Create: `server/src/settings.rs` (kripto + handler)
- Modify: `server/src/db.rs` (dua query), `server/src/main.rs` (state `settings_key: [u8; 32]`, route, env, tes)
- Modify: `.github/workflows/server.yml` (env `SETTINGS_KEY` tes di job test)

**Interfaces:**
- Produces: `GET /settings` → `200 {voiceprint?, speak?}` | `404 {"error":"belum ada pengaturan"}`;
  `PUT /settings` body objek JSON (≤ 64 KB) → `200` objek hasil gabungan | `400 {"error":"harus objek JSON"}`.
- `settings::seal(key: &[u8; 32], plain: &[u8]) -> Result<Vec<u8>, String>`,
  `settings::open(key: &[u8; 32], blob: &[u8]) -> Option<Vec<u8>>`.
- `Db::settings(&self, sub: &str) -> Result<Option<Vec<u8>>, String>`,
  `Db::set_settings(&self, sub: &str, blob: &[u8], now: u64) -> Result<(), String>` (UPSERT).

- [ ] **Step 1: Tes gagal** — di `settings.rs`:
  `seal_open_roundtrip` (open(seal(x)) == x; dua seal dari x berbeda), `open_rejects_wrong_key_and_tamper`
  (kunci lain → None; ubah satu byte → None; blob < 12 byte → None).
  Di `main.rs` tests: `settings_follow_the_account`:
  ```rust
  let s = state().await;
  assert_eq!(call_on(&s, "GET", "/settings", Some(&session("u1")), json!(null)).await.0, StatusCode::NOT_FOUND);
  let (st, b) = call_on(&s, "PUT", "/settings", Some(&session("u1")), json!({"voiceprint": "VP", "speak": false})).await;
  assert_eq!(st, StatusCode::OK, "{b}");
  call_on(&s, "PUT", "/settings", Some(&session("u1")), json!({"speak": true})).await;
  assert_eq!(call_on(&s, "GET", "/settings", Some(&session("u1")), json!(null)).await.1, json!({"voiceprint": "VP", "speak": true}));
  assert_eq!(call_on(&s, "GET", "/settings", Some(&session("u2")), json!(null)).await.0, StatusCode::NOT_FOUND);
  assert_eq!(call_on(&s, "PUT", "/settings", Some(&session("u1")), json!([1])).await.0, StatusCode::BAD_REQUEST);
  let raw = s.db.settings("u1").await.unwrap().unwrap();
  assert!(!String::from_utf8_lossy(&raw).contains("VP"));
  ```
  `settings_need_a_session`: tanpa token → 401; token kacamata (`paired_token`) → 401.
  State tes: `settings_key: [7u8; 32]`.
- [ ] **Step 2:** `cargo test -p sorarin-server settings` → FAIL (belum ada).
- [ ] **Step 3: Implementasi.**
  Tabel: `CREATE TABLE IF NOT EXISTS settings (sub text PRIMARY KEY, blob bytea NOT NULL, updated_at bigint NOT NULL);`
  `seal/open` pakai `ring::aead::LessSafeKey` + `AES_256_GCM`, nonce dari `getrandom::fill`.
  `PUT`: baca blob lama (open → objek, atau `{}`), timpa kunci dari body, seal, `set_settings`. Gagal DB →
  `devices::store_down`. Blob lama yang gagal dibuka (kunci diganti) → perlakukan sebagai `{}` dan log.
  `main()`: `SETTINGS_KEY` → base64 decode → `[u8; 32]`, `expect("SETTINGS_KEY: base64 dari 32 byte")`.
- [ ] **Step 4:** `cargo test -p sorarin-server` → semua PASS; `cargo clippy -p sorarin-server` bersih.
- [ ] **Step 5:** Commit `Server: settings follow the account, AES-256-GCM in Postgres`.

### Task 2: Engine HP — `SetVoiceprint` masuk, `VoiceprintSaved` keluar

**Files:**
- Modify: `app/native/hub/src/signals/mod.rs`, `app/native/hub/src/phone.rs`
- Regenerate: binding Dart (`rinf gen`, seperti biasa di proyek ini)

**Interfaces:**
- Produces (signals, dipakai Task 3 dan 4):
  `PhoneCommand::SetVoiceprint { json: String }`, `UiCommand::SetVoiceprint { json: String }` (ditambah di
  enum yang sama sekarang supaya `rinf gen` cukup sekali),
  `#[derive(Serialize, RustSignal)] pub struct VoiceprintSaved { pub json: String }` (kosong = dilupakan).

- [ ] **Step 1:** Tambah sinyal di atas.
- [ ] **Step 2:** `phone.rs`: `Cmd::SetVoiceprint(String)`; handler: `Voiceprint::from_json` (gagal → log, abaikan),
  tulis `vp_path`, `vp = Some`, `enroll = None`. Kirim `VoiceprintSaved { json }` setelah tulis di cabang
  rekam selesai dan `SetThreshold`; `VoiceprintSaved { json: "" }` di `ForgetVoice`. **Tidak** dikirim di cabang
  `SetVoiceprint` (asalnya dari akun).
- [ ] **Step 3:** `cargo build -p hub` (target host) dan `cargo check -p hub --target aarch64-linux-android` → lulus.
- [ ] **Step 4:** Commit `Phone engine: take a voiceprint from the account, report saved ones`.

### Task 3: Engine desktop — `SetVoiceprint` masuk, `VoiceprintSaved` keluar

**Files:**
- Modify: `host/src/assistant.rs` (`Job::SetVoiceprint(Voiceprint)`), `host/src/hub.rs`
  (`pub fn set_voiceprint(&mut self, json: &str)`; `Out::Voice(Some(_))` → `self.enroll = None`),
  `app/native/hub/src/desktop.rs`

**Interfaces:**
- Consumes: `UiCommand::SetVoiceprint`, `VoiceprintSaved` dari Task 2.

- [ ] **Step 1: Tes gagal** di `host/src/hub.rs` tests (atau `assistant.rs` bila hub tak bisa dibuat di tes):
  `Out::Voice(Some(0.4))` saat `enroll == Some(2)` → `enroll == None`.
- [ ] **Step 2:** `cargo test -p host voice` → FAIL.
- [ ] **Step 3:** Worker `Job::SetVoiceprint(v)`: `save_voiceprint`, `self.voice = Some(v)`, `self.takes.clear()`,
  emit `Out::Voice(Some(t))`. `hub.set_voiceprint`: parse (gagal → log), `self.enroll = None`, kirim job.
  `Out::Voice` handler: `if t.is_some() { self.enroll = None; }`.
  `desktop.rs`: `UiCommand::SetVoiceprint { json } => hub.set_voiceprint(&json)`. Di loop view: simpan
  `last_voice: Option<Option<f32>>`; tampilan pertama hanya mengisi nilainya; setiap `v.voice` berubah →
  `VoiceprintSaved { json: speaker::load_voiceprint().map(|p| p.to_json()).unwrap_or_default() }`.
- [ ] **Step 4:** `cargo test -p host` PASS; `cargo build -p hub` lulus.
- [ ] **Step 5:** Commit `Desktop engine: take a voiceprint from the account, report saved ones`.

### Task 4: Dart — tarik, terapkan, dorong; onboarding melewati rekam suara

**Files:**
- Create: `app/lib/settings_sync.dart`, `app/test/settings_sync_test.dart`
- Modify: `app/lib/engine.dart` (abstrak `void setVoiceprint(String json);`), `app/lib/engine_phone.dart`,
  `app/lib/engine_desktop.dart`, `app/lib/home.dart`, `app/lib/onboarding.dart`

**Interfaces:**
- Consumes: `api()` dari `session.dart`, sinyal Task 2.
- Produces:
  `Future<Map<String, Object?>?> pullSettings()` — `GET /settings`, timeout 5 s; 200 → map (juga disimpan sebagai
  "diketahui"), 404/error/timeout → `null`.
  `Future<void> pushSettings(Map<String, Object?> update)` — `PUT` hanya `unsent(...)`; gagal diabaikan (log).
  `Map<String, Object?> unsent(Map<String, Object?> known, Map<String, Object?> update)` — buang kunci yang
  nilainya sama dengan `known`, dan `voiceprint` kosong.
  `Onboarding({required SoraHomeState home, bool inherited = false})`.

- [ ] **Step 1: Tes gagal** `settings_sync_test.dart`:
  ```dart
  expect(unsent({'speak': true}, {'speak': true}), isEmpty);
  expect(unsent({'speak': true}, {'speak': false}), {'speak': false});
  expect(unsent({}, {'voiceprint': ''}), isEmpty);
  expect(unsent({'voiceprint': 'A'}, {'voiceprint': 'B'}), {'voiceprint': 'B'});
  ```
- [ ] **Step 2:** `flutter test test/settings_sync_test.dart` → FAIL.
- [ ] **Step 3: Implementasi.**
  - Kedua engine: `setVoiceprint` kirim `SetVoiceprint`; dengarkan `VoiceprintSaved` →
    `pushSettings({'voiceprint': json})`; `setSpeak` juga `pushSettings({'speak': on})`.
  - `home._boot`: setelah sesi ada, `final synced = await pullSettings();` lalu
    `final vp = synced?['voiceprint']; if (vp is String && vp.isNotEmpty) engine.setVoiceprint(vp);`.
    Onboarding dibuat dengan `inherited: vp is String && vp.isNotEmpty`. Setelah `engine.start(...)`:
    `if (synced?['speak'] is bool) engine.setSpeak(synced!['speak'] as bool);` (gema dibuang `unsent`).
  - `onboarding.dart`: `'voice'` tidak masuk `_steps` bila `inherited`; saat masuk `'glasses'` dengan `inherited`,
    `await _engine.start(widget.home.session ?? '')` dulu (link Bluetooth biasanya dimulai di langkah voice).
- [ ] **Step 4:** `flutter test` PASS; `dart analyze` bersih.
- [ ] **Step 5:** Commit `App: settings follow the account; onboarding skips the voice step when inherited`.

### Task 5: Deploy dan uji dua perangkat

- [ ] **Step 1:** Buat kunci (`openssl rand -base64 32`), simpan sebagai secret Azure:
  `az containerapp secret set -n sorarin-api -g sorarin --secrets settings-key=<kunci>` lalu
  `az containerapp update -n sorarin-api -g sorarin --set-env-vars SETTINGS_KEY=secretref:settings-key`.
  Tambah `SETTINGS_KEY` ke `server/.env` lokal. Push → workflow `server.yml` hijau, `/health` 200.
- [ ] **Step 2:** HP (sudah onboarding): ubah ambang di Pengaturan → log server/`GET /settings` berisi voiceprint.
- [ ] **Step 3:** Desktop: hapus `onboarded` dan `~/esp32-checker/voiceprint.json`, login (QR) → onboarding tanpa
  langkah rekam suara; Pengaturan menampilkan ambang yang sama dengan HP; Sora menjawab suara pemilik.
- [ ] **Step 4:** Sebaliknya: rekam ulang di desktop → HP (setelah buka ulang aplikasi) memakai voiceprint baru.
