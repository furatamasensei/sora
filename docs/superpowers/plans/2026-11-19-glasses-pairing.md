# Glasses Pairing & Activation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The glasses refuse to work until a signed-in phone pairs them by QR. Paired, they call the AI through the Sorarin server with their own device token. An unpair from the phone sends them back to pairing mode.

**Architecture:** The server keeps pairing records in Cloudflare R2, behind a small `Store` trait so tests run in memory. It issues pair codes, device tokens and the unpair signal (`410`). The firmware gains a pairing mode: it scans a QR in grayscale VGA, joins the WiFi in the QR, claims the code and stores WiFi + token in NVS. A white WS2812 LED on GPIO48 shows the state. The phone app gets a "Kacamata" page: status, a QR to pair, and unpair.

**Tech Stack:** axum 0.8 + `rusty-s3` (R2 over the S3 API) + `reqwest`; ESP-IDF Rust (`esp-idf-hal` 0.47 RMT, `rqrr`); Flutter (`qr_flutter`, `network_info_plus`).

**Spec:** `docs/superpowers/specs/2026-11-19-glasses-pairing-design.md`

## Global Constraints

- All user-facing text is in Bahasa Indonesia, like the existing code.
- R2 objects: `devices/<device_id>.json` = `{"owner_sub","paired_at"}`, `owners/<sub>/<device_id>` (empty marker, used for listing), `pair-codes/<code>.json` = `{"sub","exp"}`.
- Pair code: valid for 10 minutes, single use, deleted once claimed.
- Device token: JWT HS256 with `{sid: device_id, sub: owner_sub, kind: "device"}` and no `exp`. It is valid only while the pairing record matches.
- Record missing or owned by someone else → `410` with `{"error":"unpaired"}`. A bad or foreign signature → `401` (it never wipes anything).
- The pairing-record check is cached on the server for 30 seconds.
- An idle, online pair of glasses calls `GET /devices/me` every 5 minutes.
- `device_id` = the glasses' WiFi STA MAC as `AABBCCDDEEFF` (uppercase hex, no separators).
- QR payload: JSON `{"s": ssid, "p": password, "c": code}`.
- NVS keys (namespace `sora`, ≤ 15 characters): `wifi_ssid`, `wifi_pass`, `dev_token`. The old `env` key is deleted at boot.
- LED: always white. Off = off, dim solid (≈ 8/255) = on and paired, aircraft-strobe double flash = pairing: bright white (255) 80 ms on, 120 ms off, 80 ms on, 1000 ms off, repeating.
- Unpaired glasses answer only `Ping` and `GetInfo`. Every other request gets `Response::Error("kacamata belum dipasangkan")`.
- The glasses build their env as `phone.env` (shared: `app/native/hub/phone.env`) + `WIFI_SSID`/`WIFI_PASSWORD` + `<P>_API_KEY=<device token>` for OPENROUTER, GROQ, OPENCODE, TAVILY.
- New R2 secrets on the server: `R2_ACCOUNT_ID`, `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`, `R2_BUCKET`.

## Review Focus

- A WiFi password with quotes, `\` or non-ASCII characters (and an open network with an empty password) has to survive the QR round trip. Owner: Task 1 test `qr_roundtrip_odd_password`.
- Two phones claiming the same code, or the same glasses claimed while still paired to another account: the second claim gets `409`/`400`, never a second owner. Owner: Task 3 test `claim_rules`.
- After unpair, a device token served from the 30-second cache keeps working for up to 30 s, then gets `410`. A `DELETE` on the same instance drops the cache entry at once. Owner: Task 3 test `unpair_sends_410`.
- Glasses that lose WiFi while paired must not wipe themselves: only a `410` wipes, while timeouts and `401` do not. Owner: Task 1 test `only_410_unpairs`.
- `DELETE /devices/{id}` from an account that doesn't own it must not unpair it. Owner: Task 3 test `only_owner_unpairs`.

---

### Task 1: Pairing helpers in `core` (QR payload, glasses env, unpair rule)

**Files:**
- Create: `core/src/pairing.rs`
- Modify: `core/src/lib.rs` (`pub mod pairing;`)

**Interfaces:**
- Produces:
  - `pub struct Qr { pub ssid: String, pub password: String, pub code: String }`
  - `pub fn parse_qr(text: &str) -> Option<Qr>`: JSON `{"s","p","c"}`; `None` if any key is missing or `s`/`c` is empty.
  - `pub fn glasses_env(built: &str, ssid: &str, password: &str, token: &str) -> String`: `built` + `WIFI_SSID=`, `WIFI_PASSWORD=` and the four `<P>_API_KEY=<token>` lines.
  - `pub fn unpaired(status: u16) -> bool`: true only for `410`.
  - `pub const SERVER: &str = "https://sorarin-api.kindsmoke-5946e350.indonesiacentral.azurecontainerapps.io";`

- [ ] **Step 1: Write failing tests** in `core/src/pairing.rs`:
  - `qr_roundtrip_odd_password`: `parse_qr(&json!({"s":"Rumah 5G","p":"a\"b\\c é","c":"K7Q2"}).to_string())` gives those exact strings; `{"s":"Kafe","p":"","c":"X"}` parses (open network).
  - `qr_rejects_garbage`: `parse_qr("hello")`, `{"s":"","p":"x","c":"y"}` and `{"s":"a","p":"x"}` are all `None`.
  - `glasses_env_has_keys`: `parse_config(&glasses_env("LLM_PROVIDER=openrouter\n…full phone.env-like base…", "w", "p", "tok"))` is `Ok`, and the text contains `GROQ_API_KEY=tok` and `WIFI_SSID=w`.
  - `only_410_unpairs`: `unpaired(410)` is true; `401`, `500`, `0` are false.
- [ ] **Step 2: Run** `cargo test -p sora-core pairing`. Expected: FAIL (module missing).
- [ ] **Step 3: Implement** the functions above, with `serde_json` (already a dependency of core).
- [ ] **Step 4: Run** `cargo test -p sora-core`. Expected: PASS, with the earlier tests still green.
- [ ] **Step 5: Commit** `core: pairing helpers (QR payload, glasses env)`.

### Task 2: Server storage seam (`Store`, in-memory + R2)

**Files:**
- Create: `server/src/store.rs`
- Modify: `server/Cargo.toml` (add `rusty-s3`), `server/src/main.rs` (`AppState.store: Arc<dyn Store>`; build `R2Store` from the four `R2_*` vars in `main`, `MemStore` in the test `state()`)

**Interfaces:**
- Produces:
  ```rust
  #[async_trait::async_trait] // or a boxed-future trait object; builder's call
  pub trait Store: Send + Sync {
      async fn get(&self, key: &str) -> Result<Option<Vec<u8>>, String>;
      async fn put(&self, key: &str, body: Vec<u8>) -> Result<(), String>;
      async fn delete(&self, key: &str) -> Result<(), String>;
      async fn list(&self, prefix: &str) -> Result<Vec<String>, String>; // full keys
  }
  pub struct MemStore(/* Mutex<BTreeMap<String, Vec<u8>>> */);
  pub struct R2Store { /* rusty_s3::Bucket, Credentials, reqwest::Client */ }
  impl R2Store { pub fn new(account: &str, key_id: &str, secret: &str, bucket: &str, http: reqwest::Client) -> Result<Self, String>; }
  ```
  R2 endpoint: `https://<account>.r2.cloudflarestorage.com`, region `auto`, path-style. Presigned URLs are valid for 60 s and are sent with the shared `reqwest` client.

- [ ] **Step 1: Write failing test** `mem_store_basics`: put `a/1`, `a/2`, `b/1`; `list("a/")` == `["a/1","a/2"]`; get of a missing key is `None`; after delete, get is `None`.
- [ ] **Step 2: Run** `cargo test -p sorarin-server store`. Expected: FAIL.
- [ ] **Step 3: Implement** `MemStore` and `R2Store`. Get on R2 maps `404` to `Ok(None)`; list parses `ListObjectsV2` via `rusty_s3::actions::ListObjectsV2::parse_response`.
- [ ] **Step 4: Run** `cargo test -p sorarin-server`. Expected: PASS. The existing three tests still pass with `MemStore`.
- [ ] **Step 5: Commit** `server: storage seam with R2 and in-memory stores`.

### Task 3: Server pairing API + device tokens in the middleware

**Files:**
- Create: `server/src/devices.rs` (routes + record logic)
- Modify: `server/src/auth.rs` (device token issue/verify), `server/src/main.rs` (routes, middleware, `AppState.paired_cache: RwLock<HashMap<String, (String, Instant)>>`)

**Interfaces:**
- Consumes: `Store` (Task 2), `auth::verify` (existing).
- Produces:
  - `auth::issue_device(secret, device_id, sub) -> String`, `auth::verify_device(secret, token) -> Option<Device>` with `Device { sid, sub }` (rejects session tokens via `kind == "device"`; no `exp` required).
  - Middleware result: `req.extensions` gets a `Caller { sub: String, device: Option<String> }`. A session token gives `device: None`. A device token is checked against `devices/<sid>.json` (cached for 30 s); missing or different owner → `410 {"error":"unpaired"}`.
  - Routes (all behind the middleware except `claim`):
    - `POST /devices/pair-code` (session only) → `{"code": "<8 chars, A-Z2-9>", "expires_in": 600}`
    - `POST /devices/claim` `{code, device_id}` (no auth) → `{"token"}`; unknown or expired code → `400 "kode pairing tidak berlaku"`; device owned by another sub → `409 "kacamata masih terpasang di akun lain"`; same owner → new token.
    - `GET /devices` (session) → `[{"id","paired_at"}]` of the caller.
    - `DELETE /devices/{id}` (session, owner only, otherwise `404`) → `204`; removes both objects and the cache entry.
    - `GET /devices/me` (device) → `{"id","paired_at"}`.
  - `device_id` is validated as 12 uppercase hex characters (`400` otherwise).
  - Random codes come from `getrandom` (add to Cargo.toml).

- [ ] **Step 1: Write failing tests** in `server/src/main.rs` tests, reusing `call()` (extend it to return the status for an empty body):
  - `pair_then_use_ai`: session A → pair-code → claim `{code, "D885ACD41140"}` → the device token on `/v1/openrouter/chat/completions` gives `503` (passes auth; no provider key in tests); `GET /devices/me` gives `200`; `GET /devices` as A lists `D885ACD41140`.
  - `claim_rules`: reusing a code → `400`; a code older than 600 s (write the record with `exp` in the past through the store) → `400`; B claims the same device with B's code while A owns it → `409`; A claims again with a fresh code → `200`.
  - `unpair_sends_410`: after `DELETE /devices/D885ACD41140` as A, the device token on `/devices/me` and on `/v1/...` → `410` with `error == "unpaired"`; a garbage token → `401`.
  - `only_owner_unpairs`: B's `DELETE` → `404`, and A's device still answers `200` on `/devices/me`.
  - `device_token_cannot_pair`: a device token on `POST /devices/pair-code` → `401`.
- [ ] **Step 2: Run** `cargo test -p sorarin-server`. Expected: the new tests FAIL.
- [ ] **Step 3: Implement** `auth.rs` additions, `devices.rs` handlers, and the middleware change. Mount `/devices/*` and `/v1/*` behind the middleware; `/devices/claim` outside it.
- [ ] **Step 4: Run** `cargo test -p sorarin-server`. Expected: all PASS.
- [ ] **Step 5: Commit** `server: glasses pairing API and device tokens`.

### Task 4: Protocol + host: drop `SetConfig`, report `paired`, gate unpaired glasses

**Files:**
- Modify: `protocol/src/lib.rs` (remove `Request::SetConfig`; add `pub paired: bool` at the end of `DeviceInfo`), `firmware/src/main.rs` (`Board::handle` gate, `info().paired`, drop `RELOAD`/`SetConfig` arm), `firmware/src/engine.rs` (drop `save_config`), `host/src/hub.rs` (drop `send_config`; when `Info.paired == false`, set `notice` to `"Kacamata belum dipasangkan. Pasangkan lewat HP."`), `app/native/hub/src/desktop.rs` + `app/native/hub/src/signals/mod.rs` (drop `UiCommand::SendConfig`), `app/lib/desktop.dart:646` (drop the button), `desktop/src/main.rs:898` and `desktop/examples/cmd.rs` (drop `setconfig`)

**Interfaces:**
- Produces: `fn paired(nvs: &EspDefaultNvsPartition) -> bool` in `firmware/src/engine.rs` (true when the NVS `dev_token` exists), used by `Board::handle`, `info()` and Task 6.

- [ ] **Step 1: Write failing test** in `protocol` (tests module): `info_roundtrip_has_paired`: encode/decode `Response::Info(DeviceInfo { paired: true, ..Default::default() })`, and `paired` survives.
- [ ] **Step 2: Run** `cargo test -p protocol`. Expected: FAIL (no field).
- [ ] **Step 3: Implement** the edits listed under Files. In `Board::handle`, before the `match`: `if !engine::paired(&self.nvs) && !matches!(req, Request::Ping(_) | Request::GetInfo) { return Response::Error("kacamata belum dipasangkan".into()) }`. Then run `rg -n "SetConfig|send_config|SendConfig"` and check nothing is left outside the spec docs.
- [ ] **Step 4: Run** `cargo test --workspace && cargo build --workspace`, then `cd firmware && . ~/export-esp.sh && cargo build --release`, and `cd app && flutter analyze`. Expected: all pass with no new warnings.
- [ ] **Step 5: Commit** `Unpaired glasses refuse the laptop; no more .env to the glasses`.

### Task 5: White status LED (WS2812, GPIO48)

**Files:**
- Create: `firmware/src/led.rs`
- Modify: `firmware/src/main.rs` (`mod led;`, `led::spawn(p.rmt.channel0, p.pins.gpio48)` before `psram_stacks(true)`; initial state from `engine::paired`)

**Interfaces:**
- Produces: `pub enum Led { Off, On, Pairing }`, `pub fn set(state: Led)` (stored in a static `AtomicU8`), `pub fn spawn(channel, pin) -> anyhow::Result<()>`: a 3 KB-stack thread that redraws on change and, in `Pairing`, plays the double flash (bright 80 ms on, 120 ms off, 80 ms on, 1000 ms off).
- Encoding: WS2812 GRB, timings T0H 350 ns / T0L 800 ns / T1H 700 ns / T1L 600 ns, reset > 280 µs, through `TxChannelDriver` + `SimpleEncoder`, as in `esp-idf-hal-0.47.0/examples/rmt_simple_encoder.rs` (proven on this board, 2026-11-19). White dim = `(8, 8, 8)`.

- [ ] **Step 1: Build** with `cd firmware && . ~/export-esp.sh && cargo build --release`. Expected: compiles.
- [ ] **Step 2: Hardware check** on `./flash.sh /dev/ttyACM0` with NVS holding no `dev_token`. Expected: the LED double-flashes bright white about once a second. Ask the user to confirm what they see (physical observation).
- [ ] **Step 3: Commit** `firmware: white status LED`.

### Task 6: Firmware pairing mode (QR scan → WiFi → claim) and unpair handling

**Files:**
- Create: `firmware/src/pairing.rs`
- Modify: `firmware/Cargo.toml` (add `rqrr`), `firmware/src/camera.rs` (`pub enum Mode { Photo, Scan }`, `pub fn reinit(mode: Mode) -> Result<(), EspError>`: `esp_camera_deinit` then init. Scan = `PIXFORMAT_GRAYSCALE`, `FRAMESIZE_VGA`, `fb_count 1`; Photo = today's config), `firmware/src/engine.rs` (load WiFi + token from NVS instead of `env`; build env with `sora_core::pairing::glasses_env(include_str!("../../app/native/hub/phone.env"), …)`; 5-minute `/devices/me` check; on `410`, wipe and restart), `firmware/src/main.rs` (delete the NVS `env` key at boot)

**Interfaces:**
- Consumes: `sora_core::pairing::{parse_qr, glasses_env, unpaired, SERVER}` (Task 1), `led::set` (Task 5), `Board::wifi_connect` (existing), `EspHttp` (existing), server `/devices/claim` + `/devices/me` (Task 3).
- Produces: `pub fn run_until_paired(board: &Arc<Mutex<Board>>, nvs: &EspDefaultNvsPartition, tx: &Tx)`: blocks in the engine thread until `dev_token` is stored. Then `pub fn forget(nvs)`: removes `wifi_ssid`, `wifi_pass` and `dev_token`, then calls `esp_restart()`.
- Flow in `run_until_paired`: `led::set(Pairing)` → `camera::reinit(Scan)` + `standby(false)` → every 300 ms grab a frame and run `rqrr::PreparedImage::prepare_from_greyscale` → `parse_qr` → `wifi_connect` (on failure, log it and keep scanning) → `POST {SERVER}/devices/claim` → store the three NVS keys → `camera::reinit(Photo)` → `led::set(On)` → say "Kacamata sudah tersambung" through the TTS of the new env. A claim answered with `409`/`400` → speak the server's error text if the speaker works, otherwise log it, and keep scanning.
- `engine::run`: `if !paired(&nvs) { pairing::run_until_paired(..) }` before the settings load; `set_status("belum dipasangkan: tunjukkan QR dari HP")` while scanning.

- [ ] **Step 1: Build** with `cd firmware && . ~/export-esp.sh && cargo build --release`. Expected: compiles. The size reported by `espflash` stays under the 4 MB app partition.
- [ ] **Step 2: Hardware check (scan only)**: flash, then show a QR of `{"s":"<test ssid>","p":"<pass>","c":"TEST1234"}` on a screen about 20 cm away. Expected: the `Response::Log` stream over USB (`cargo run --example cmd -- /dev/ttyACM0 info`) shows the QR was read and WiFi connected, then the claim fails with `400` (fake code), and the LED keeps blinking.
- [ ] **Step 3: Commit** `firmware: pairing mode with QR scan and unpair handling`.

### Task 7: App "Kacamata" page (status, pair by QR, unpair)

**Files:**
- Create: `app/lib/glasses.dart`, `app/test/glasses_test.dart`
- Modify: `app/pubspec.yaml` (`qr_flutter`, `network_info_plus`), `app/lib/session.dart` (`Future<(int, dynamic)> api(String method, String path, {Object? body})`: JSON request with `Authorization: Bearer <savedSession()>`), `app/lib/phone.dart:289-315` (drawer `ListTile` "Kacamata", icon `TablerIcons.eyeglass`)

**Interfaces:**
- Consumes: server routes (Task 3), `savedSession()` (existing).
- Onboarding (user decision 2026-11-19): `phone.dart` onboarding gets a skippable step "Punya kacamata Sorarin?" with **Pasangkan** (opens the same pairing flow) and **Lewati**, placed after the permission steps and before "Selesai". The drawer page stays for later pairing and unpair.
- Camera preview (user decision 2026-11-19, for aiming): while unpaired and a phone is linked over the BLE bridge (`firmware/src/phone.rs`, newline JSON), the glasses notify `{"t":"scan","w":80,"h":60,"px":"<base64 8-bit gray>"}` about every 500 ms (downsampled from the VGA scan frame). The pairing screen shows the QR with this live thumbnail under it ("Yang dilihat kacamata"), so the user can aim.
- Produces: `String pairingPayload(String ssid, String password, String code)` → `jsonEncode({'s': ssid, 'p': password, 'c': code})`; `class GlassesPage extends StatefulWidget`.
- Page: the list from `GET /devices`: "Belum ada kacamata", or "Tersambung sejak <tanggal>" with a "Lepas pasangan" button (confirm dialog → `DELETE`). A "Pasangkan kacamata" button opens: the WiFi name prefilled from `NetworkInfo().getWifiName()` (quotes stripped, editable), a password field, "Buat QR" → `POST /devices/pair-code` → a full-width white QR plus the text "Arahkan kacamata ke QR ini" → polls `GET /devices` every 2 s until a device with `paired_at` after the code was made appears → "Kacamata tersambung" and back. A `401` anywhere sends the user to the login flow that `session.dart` already uses.

- [ ] **Step 1: Write failing test** `pairing_payload_matches_core`: `jsonDecode(pairingPayload('Rumah 5G', 'a"b\\c é', 'K7Q2'))` equals `{'s': 'Rumah 5G', 'p': 'a"b\\c é', 'c': 'K7Q2'}` (the same values as Task 1's test).
- [ ] **Step 2: Run** `cd app && flutter test test/glasses_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement** `glasses.dart`, the `api()` helper and the drawer entry; `flutter pub add qr_flutter network_info_plus`.
- [ ] **Step 4: Run** `flutter test && flutter analyze`. Expected: PASS, no new issues. Then `hot_restart` the running phone app and open the drawer → Kacamata. Expected: the page shows "Belum ada kacamata" (the server isn't deployed yet, so an error text is also acceptable here).
- [ ] **Step 5: Commit** `app: Kacamata page with QR pairing and unpair`.

### Task 8: Deploy + end-to-end on the real glasses

**Files:**
- Modify: `.github/workflows/server.yml` only if the new secrets need wiring there (Container App secrets are set with `az containerapp secret set`).

- [ ] **Step 1:** Get from the user: an R2 bucket + an API token (Object Read & Write) → set the four `R2_*` secrets on the Container App and map them to env vars.
- [ ] **Step 2:** Push to `main` and wait for the server workflow. Then `curl -s $SERVER/health` → `ok`; `curl -s -X POST $SERVER/devices/claim -d '{}' -H 'content-type: application/json'` → `400`/`422` (not `404`).
- [ ] **Step 3: End-to-end:** flash the glasses (Task 6 build) → the phone app pairs them by QR. Expected: the LED goes dim solid, Sora says "Kacamata sudah tersambung", and the page shows "Tersambung". The wake word on the glasses gets an AI reply (via the device token).
- [ ] **Step 4: Unpair:** unpair on the phone. Expected: within 5 minutes (or at the next request plus up to 30 s) the glasses restart and blink again. The laptop hub shows "Kacamata belum dipasangkan".
- [ ] **Step 5: Commit** any fixes, then update `README.md` (pairing flow, LED meanings; drop the `.env`-to-glasses text).
