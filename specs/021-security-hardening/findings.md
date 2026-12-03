# Security findings — 021-security-hardening

Date: 2026-12-03. Scope: `sora` (app + Rust core) at `feat/security`, `sorarin` (server) at `feat/security`.
Values are never reproduced here; only locations and decisions.

## 1. Committed secrets

Method: every tracked text file in both worktrees (excluding `.git`, build output, binaries) scanned for private-key
blocks and the key shapes used by OpenAI/OpenRouter (`sk-`), Groq (`gsk_`), Tavily (`tvly-`), Google (`AIza`),
GitHub (`ghp_`, `gho_`…), Slack and AWS (`AKIA`); CI workflows included.

| Location | What | Verdict |
|----------|------|---------|
| `core/src/redact.rs` | example strings used to test redaction | false positive, not credentials |
| `server/src/testdata/google_test_key.pem` | RSA test key for signed-token tests | test-only key, never used against Google |
| `.github/workflows/android-release.yml` | all secrets arrive as `${{ secrets.* }}` | nothing hardcoded |
| `app/native/hub/phone.env` | provider settings only, no `*_API_KEY` | nothing to leak |

No live credential is committed. `app/.env` (desktop OAuth client id/secret for `--dart-define-from-file`) is not in
the repo and is gitignored.

## 2. Keys the app ships

- The release workflow builds without `--dart-define-from-file`, so `GOOGLE_DESKTOP_CLIENT_ID`/
  `GOOGLE_DESKTOP_CLIENT_SECRET` are empty in the Play build: the app ships no provider key at all.
- `phone.env` (bundled in the hub) has no `*_API_KEY`; the glasses receive the session token as the key and the
  server's proxy substitutes the real provider key.
- The only credential-shaped value in the source is the public Web OAuth client id (`webClientId`), which is not a
  secret. The OpenRouter key used by CI feeds the changelog script only, never the APK.
- Action taken: none needed. Every provider the app calls already goes through `/v1/{provider}/…` on the server.

## 3. Certificate pinning

- Pins (base64 SHA-256 SPKI): issuing intermediate `Cgcdqp4tWwaW/5zVT0SzM3JVarwR9qZzaApjgFqeVic=`, backup CA-family
  root `SwPJlmyGOywAipWl7ZJUBwRIx7IZ0oMQL2psW26OKs0=`. Procedure and dates: `docs/cert-pinning.md`.
- Scope: only the deployed host on HTTPS; local `SORARIN_SERVER`, plain HTTP and provider hosts keep the platform
  roots.
- Known limit: `ureq` exposes trust anchors, not a verifier hook, so the Rust client pins the CA family (the Dart
  client trusts the same two CAs). Both still run full webpki verification and both reject any chain from another CA,
  which is the attack (rogue/proxy CA) this feature is for. Documented in `docs/cert-pinning.md`.
- The pinned root's cross-certificate expires 2029-06-19; a release with new pins must ship before that date.
- The glasses firmware uses the ESP-IDF TLS client, not `ureq`, so it is not pinned by this change; it speaks to the
  same host with a device token. Adding the same pins there is a separate change (the firmware's CA bundle).

## 4. Android release build

- R8 minification and resource shrinking are on for release with keep rules for the Flutter embedding.
- `android:allowBackup="false"`, `fullBackupContent="false"`: secure storage and the cache cannot be pulled through a
  device backup.
- Cleartext blocked in release; a debug-only network security config allows `127.0.0.1`, `localhost` and
  `10.0.2.2` so `SORARIN_SERVER=http://127.0.0.1:8080` keeps working.
- `FLAG_SECURE` is set while the pairing QR (Wi-Fi password + one-time code) or the computer sign-in QR is on screen.
- Exported-component audit: `MainActivity` (launcher), the notification-listener service, the assistant services and
  the speech-recognition service must be exported because the OS binds them (each is guarded by its platform
  permission). The foreground service and both notification receivers are `exported="false"`. Nothing was exported
  that does not have to be.
- A rooted phone or an emulator only writes a log line (`MainActivity.warnIfUnusualDevice`); nothing blocks or nags the
  owner.
- Note: `INTERNET` reaches the release manifest through `google_sign_in_android`'s manifest rather than ours; it
  works today but is not under this repo's control.

## 5. Session tokens

- A session token is an encrypted payload (`sub`, `email`, `exp`) with a 30-day `exp`; it is not stored in a
  session table, so it cannot be revoked individually. Signing in again issues a new token but does not invalidate the
  old one; only its expiry ends it. Accepted: the app signs in silently with the Google account it already has, and a
  stolen token is bound to nothing but the account.
- Device (glasses) tokens have no `exp` of their own; every request checks the pairing row (cached 30 s), so unpairing
  takes effect within 30 seconds and the glasses get `410 device_unpaired`.
- No code change: the lifetime is a product decision, and the pairing check already bounds device tokens.

## 6. Dependencies

- `cargo audit` is not installed in this environment and installing it needs a build, so the advisory scan was not
  run here. `flutter pub outdated` and `flutter analyze` could not run either: the Flutter tool cannot read the SDK's
  engine version in this sandbox ("Access is denied"). Both are left for the integrator to run at the PR gate.
- Dependency changes made by this feature: `sha2` added to `sora-core` (pure Rust, no C/OpenSSL, safe for the
  ESP-IDF build). No other new crate. `cargo hakari generate` must run because a workspace crate gained a dependency.
- No dependency that pulls `openssl`/`native-tls` was added; the Android cross-compile constraints still hold.

## 7. Server

- **CORS** (`server/src/config/mod.rs`): every path answers preflights (`paths = ["*"]`), because no Sorarin route
  lives under the framework's default `api/*`. Origins come from `WEB_ORIGINS` (comma separated, blanks ignored);
  `WEB_ORIGINS_DEV` adds `http://localhost:<port>` and `http://127.0.0.1:<port>` only. Methods are GET/POST/PUT/
  PATCH/DELETE/OPTIONS, allowed headers are `Authorization`, `Content-Type`, `X-Name`, `X-Timezone-Offset`, `X-Qr-Secret`,
  exposed headers are `Retry-After`, `X-RateLimit-Limit`, `X-RateLimit-Remaining`, preflight cached 600 s,
  credentials off. Webhooks never carry an `Origin`, so they are unaffected.
  - Setting `WEB_ORIGINS` in the container app is required for the web client; an unset value keeps the framework's
    "any origin" default so nothing that works today breaks. With bearer tokens (no cookies) a wildcard origin does
    not let another site read a response without the token.
- **Security headers** (`server/src/http/middleware/security.rs`, appended after the framework's own): HSTS
  `max-age=15552000; includeSubDomains`, `X-Content-Type-Options: nosniff`, `Referrer-Policy: no-referrer`,
  `X-Frame-Options: DENY` and `Content-Security-Policy: default-src 'none'; frame-ancestors 'none'; base-uri 'none'`.
  The API serves JSON only, so default-deny is safe.
- **Rate limits** (`server/src/routes/mod.rs` plus `http/middleware/rate.rs`): sign-in 10/min, QR create 10/min, QR
  poll 60/min (the computer polls every 2 s), QR approve 20/min, pair-code creation 6/min, device claim 10/min, all
  counted per client IP; pairing-code creation and QR approval also carry a per-account counter (the framework's
  throttle cannot see Sorarin's caller, so the account key lives in a small middleware). Answers 429 with
  `Retry-After` and the quota headers. The IP is the request's client IP; behind the container app's ingress the
  framework's trusted-proxy handling applies. Counts live in the cache store (per process with the default memory
  store).
- **Body limits**: sign-in, device claim and QR approve 8 KiB, QR create and pair-code creation 1 KiB; the global
  16 MiB and per-route limits are unchanged.
- **Per-account isolation**: `server/tests/account_isolation_tests.rs` proves, per store, that account B cannot read
  or delete account A's data and that A's data survives: settings, memos, finance, chat sessions, notes, agenda
  (including the calendar sync offer), paired devices, attachments (download and delete), and the integrations grant,
  its installed tools, its files and its documents. No cross-account leak was found; no handler needed changing.
- **Constant time**: the QR login secret was compared with `!=` on two hex hashes; it now uses
  `ring::constant_time::verify_slices_are_equal`. Other secret comparisons are database lookups by hash or are handled
  by the framework's token decryption, which authenticate before returning data.
- **Logs/Sentry**: the Play calls used to report the transport error's text, which contains the request URL and so the
  purchase token; they now report a stable code (`play fetch failed`, `play acknowledge failed`, `rtdn fetch failed`).
  No other handler logs a token, a provider key or a request body. Sentry still receives tracing spans, which carry the
  route path (the QR code in `/auth/qr/{code}` is short-lived and single-use) but not headers or bodies.
