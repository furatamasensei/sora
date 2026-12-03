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

See section 7 (filled by the dependency audit).

## 7. Server

Pending the server audit: CORS, security headers, rate limits, body limits, per-account isolation tests,
constant-time secret comparisons and log review are recorded here once the server work lands.
