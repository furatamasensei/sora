# Desktop QR Login Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Desktop masuk ke akun Sorarin dengan HP yang sudah login memindai QR di desktop.

**Architecture:** Server menyimpan kode login sekali pakai di Store (R2/MemStore), seperti `pair-codes`. Desktop membuat kode, menampilkan QR, dan polling; HP menyetujui kode dengan sesinya; polling berikutnya menerima sesi baru.

**Tech Stack:** Rust axum (server), Flutter (`qr_flutter` sudah ada, `mobile_scanner` baru untuk HP).

**Spec:** `docs/superpowers/specs/2026-11-20-desktop-qr-login-design.md`

## Global Constraints

- Kode: 32 byte acak base64url (43 karakter, tanpa `=`), berlaku 120 detik, `login-codes/<code>.json`.
- Isi QR: `sorarin-login:<code>`.
- Polling desktop tiap 2 detik; kode kedaluwarsa diganti otomatis.
- Login Google desktop tetap ada; tombol baru "Masuk dengan QR" membuka halaman baru, hanya di desktop.
- Menu HP: "Tautkan komputer" di drawer, hanya Android.
- Teks UI bahasa Indonesia, persis seperti spec.

## Review Focus

- Kode disetujui dua kali (dua HP) → yang kedua `400`, sesi tetap untuk akun pertama. (Task 1 test)
- Token kacamata mencoba approve → `401`. (Task 1 test)
- Kode kedaluwarsa di-poll → `410`, desktop membuat kode baru tanpa error tampil. (Task 1 test + Task 2)
- Kode berisi karakter asing/path (`../x`) → `400`, tidak pernah jadi kunci Store. (Task 1 test)
- HP memindai QR lain (bukan `sorarin-login:`) → diabaikan, kamera tetap jalan. (Task 3 test)

---

### Task 1: Server — `/auth/qr`

**Files:**
- Create: `server/src/qr_login.rs`
- Modify: `server/src/main.rs` (mod, routes, `Caller.email` via middleware, tests)
- Modify: `server/src/devices.rs` (`Caller` gets `pub email: String`; device → `""`)

**Interfaces:**
- Produces HTTP:
  - `POST /auth/qr` (tanpa login) → `200 {"code": String, "expires_in": 120}`
  - `GET /auth/qr/{code}` (tanpa login) → `202 {"status":"pending"}` | `200 {"token","email","name","photo"}` (kode dihapus) | `410 {"error":"kode kedaluwarsa"}` | `400 {"error":"kode salah"}`
  - `POST /auth/qr/approve {"code","name","photo"}` (sesi) → `204` | `400 {"error":"kode tidak berlaku"}` | `401` untuk token kacamata

- [ ] **Step 1: Tests in `main.rs` mod tests**

```rust
#[tokio::test]
async fn qr_login_flow() {
    let s = state();
    let (st, b) = call_on(&s, "POST", "/auth/qr", None, json!({})).await;
    assert_eq!((st, b["expires_in"].clone()), (StatusCode::OK, json!(120)));
    let code = b["code"].as_str().unwrap().to_string();
    assert_eq!(code.len(), 43);
    let poll = format!("/auth/qr/{code}");
    assert_eq!(call_on(&s, "GET", &poll, None, json!({})).await.0, StatusCode::ACCEPTED);
    let ok = call_on(&s, "POST", "/auth/qr/approve", Some(&session("A")), json!({"code": code, "name": "Ana", "photo": null})).await;
    assert_eq!(ok.0, StatusCode::NO_CONTENT);
    let again = call_on(&s, "POST", "/auth/qr/approve", Some(&session("B")), json!({"code": code, "name": "B", "photo": null})).await;
    assert_eq!(again.0, StatusCode::BAD_REQUEST, "approved twice");
    let (st, b) = call_on(&s, "GET", &poll, None, json!({})).await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(auth::verify(SECRET, b["token"].as_str().unwrap()).unwrap().sub, "A");
    assert_eq!((b["email"].as_str(), b["name"].as_str()), (Some("a@b.c"), Some("Ana")));
    assert_eq!(call_on(&s, "GET", &poll, None, json!({})).await.0, StatusCode::GONE, "single use");
}

#[tokio::test]
async fn qr_login_rules() {
    let s = state();
    let dev = paired_token(&s, "A").await;
    let (_, b) = call_on(&s, "POST", "/auth/qr", None, json!({})).await;
    let approve = json!({"code": b["code"], "name": "x", "photo": null});
    assert_eq!(call_on(&s, "POST", "/auth/qr/approve", Some(&dev), approve.clone()).await.0, StatusCode::UNAUTHORIZED);
    assert_eq!(call_on(&s, "POST", "/auth/qr/approve", None, approve).await.0, StatusCode::UNAUTHORIZED);
    let old = "o".repeat(43);
    s.store.put(&format!("login-codes/{old}.json"), json!({"exp": auth::tests::now() - 1, "approved": null}).to_string().into_bytes()).await.unwrap();
    assert_eq!(call_on(&s, "GET", &format!("/auth/qr/{old}"), None, json!({})).await.0, StatusCode::GONE);
    let bad = call_on(&s, "POST", "/auth/qr/approve", Some(&session("A")), json!({"code": old, "name": "x", "photo": null})).await;
    assert_eq!(bad.0, StatusCode::BAD_REQUEST, "expired code cannot be approved");
    assert_eq!(call_on(&s, "GET", "/auth/qr/..%2Fx", None, json!({})).await.0, StatusCode::BAD_REQUEST);
}
```

- [ ] **Step 2:** `cargo test -p sorarin-server qr_login` → FAIL (routes missing). (Check the crate name in `server/Cargo.toml`.)
- [ ] **Step 3:** Implement `qr_login::{create, poll, approve}` reusing `devices`' style (`store_down`, `error`). Code validity: length 43 and `[A-Za-z0-9_-]` only, checked before building the key. Missing record → `410` on poll (expired codes get deleted on poll). Store `{exp, approved: Option<{sub,email,name,photo}>}`. `approve` route goes in the `signed_in` router; device caller → `401 "login dulu"`.
- [ ] **Step 4:** `cargo test -p sorarin-server` → all PASS; `cargo clippy -p sorarin-server` clean.
- [ ] **Step 5:** Commit.

### Task 2: Desktop — tombol + halaman QR

**Files:**
- Modify: `app/lib/session.dart` (API calls)
- Create: `app/lib/qr_login.dart` (`QrLoginPage`)
- Modify: `app/lib/home.dart` (`LoginPage`: tombol "Masuk dengan QR" di bawah tombol Google, hanya `!Platform.isAndroid`; membuka `QrLoginPage`, hasilnya token → `Navigator.pop(context, token)`)

**Interfaces:**
- Produces (session.dart):
  - `Future<String> newLoginCode()` → code
  - `Future<String?> pollLoginCode(String code)` → token saat disetujui (sesi + profil disimpan seperti login Google), `null` saat menunggu; throw `LoginCodeExpired` pada 410
  - `Future<void> approveLoginCode(String code)` (dipakai Task 3; kirim `name`/`photo` dari `profile()`)
  - `const loginQrPrefix = 'sorarin-login:'` dan `String? loginCodeFrom(String scanned)`

- [ ] **Step 1:** Test `app/test/qr_login_test.dart`: `loginCodeFrom('sorarin-login:${'a'*43}') == 'a'*43`; `loginCodeFrom('WIFI:S:x;;') == null`; `loginCodeFrom('sorarin-login:../x') == null`.
- [ ] **Step 2:** `flutter test test/qr_login_test.dart` → FAIL.
- [ ] **Step 3:** Implement session.dart functions (public calls without auth header; reuse `HttpClient` pattern of `signInWithGoogle`) and `QrLoginPage` per spec mockup: back arrow, "Masuk dengan QR", `QrImageView` (putih, ~240), langkah 1–3, "Kode diperbarui otomatis"; `Timer.periodic(2s)` polling; on `LoginCodeExpired` fetch a new code; after token shows "Masuk…" then pops with token; network error shown small, polling continues.
- [ ] **Step 4:** `flutter test` PASS, `flutter analyze` clean; run `flutter run -d linux --dart-define-from-file=.env` and see the page with a QR (server must be deployed for real codes).
- [ ] **Step 5:** Commit.

### Task 3: HP — "Tautkan komputer"

**Files:**
- Modify: `app/pubspec.yaml` (`mobile_scanner`)
- Modify: `app/android/app/src/main/AndroidManifest.xml` (`android.permission.CAMERA` if missing)
- Modify: `app/lib/qr_login.dart` (`ScanLoginPage`)
- Modify: `app/lib/home.dart` (drawer `ListTile` "Tautkan komputer", icon `TablerIcons.deviceDesktop`, hanya Android)

- [ ] **Step 1:** `ScanLoginPage`: `MobileScanner`; first barcode whose `loginCodeFrom` is non-null → stop scanning, `approveLoginCode`, then "Komputer sudah masuk" and pop; other QR ignored; error → message + scan again.
- [ ] **Step 2:** `flutter analyze` clean; rebuild on phone (`flutter run -d <hp>`), scan desktop QR, desktop lands on home.
- [ ] **Step 3:** Commit.
