# Implementation Plan: Security hardening (pinning, CORS, app and server)

**Branch**: `feat/security` | **Date**: 2026-12-03 | **Spec**: [spec.md](./spec.md)

## Summary

Pin the deployed Sorarin host to the Microsoft TLS G2 CA family in both HTTP clients (Flutter app, Rust core), make
the server's CORS configurable and answer the web client safely, harden the Android release build, and close the
server's brute-force, input-size, header and cross-account gaps. Everything is proven by unit/integration tests that
the integrator runs; no behaviour changes for a user on the configured server.

## Technical Context

- App: Flutter (Dart 3.14), Dio 5 with `IOHttpClientAdapter`, `dart:io` `SecurityContext`; Android release via
  R8. Localization in four locales.
- Core: Rust 2021, `ureq` 3.5 over rustls 0.23 (trust anchors only; ureq exposes no custom verifier), `sha2` for
  the SPKI hash. The crate also builds for ESP-IDF, so the pin module must stay pure Rust.
- Server: Rust 2024 on `laravel-rust` 0.1.4; `HandleCors`/`SecurityHeaders` are already global middleware and only
  need configuration plus one extra header middleware; `Throttle` for limits; `LimitBody` for sizes.
- Storage: Postgres through the framework's models; no schema change.
- Tests: `flutter test` for Dart units, `cargo test` for core and server.
- Constraints: no builds/tests by the implementing agents; commits only, no push.

## Constitution Check

- No new paid service; no dependency that pulls OpenSSL/native-tls into the Android or ESP-IDF graph.
- Local development against `http://127.0.0.1:8080` keeps working (pinning is host- and scheme-scoped).
- User data stays on the server; the app keeps its cached-first pages (no loading-spinner regression).
- Secrets never appear in logs, code or commits.

## Project Structure

### Documentation (this feature)

```text
specs/021-security-hardening/
  spec.md
  plan.md
  tasks.md
  findings.md          # audit: secrets, shipped keys, session review, dependencies
  checklists/requirements.md
docs/cert-pinning.md   # pin values, how to rotate, expiry dates
```

### Source (app + core: `sora-security`; server: `sorarin-security`)

```text
core/src/pinning.rs                  pins, SPKI matcher, embedded CA PEMs
core/src/pins/*.pem                  issuing intermediate + CA-family root
core/src/ureq_http.rs                pinned agent for the Sorarin host, default agent elsewhere
app/lib/core/network/pinning.dart    pins, SPKI matcher, pinned SecurityContext
app/lib/core/network/api_client.dart wires the pinned HttpClient into Dio
app/android/app/build.gradle.kts     minify + shrink, signing untouched
app/android/app/proguard-rules.pro   keep rules for Flutter/rinf/plugins
app/android/app/src/main/AndroidManifest.xml          allowBackup, exported audit
app/android/app/src/main/res/xml/network_security_config.xml  cleartext policy
server/src/config/mod.rs             WEB_ORIGINS / WEB_ORIGINS_DEV -> CORS
server/src/http/middleware/security.rs  extra security headers
server/src/routes/mod.rs             throttles + body limits
server/tests/account_isolation_tests.rs, cors_security_tests.rs
```

## Phase 0 - Research (decided)

1. **Pinning mechanism.** ureq 3.5 offers no verifier injection; its rustls root set is the trust anchor. Pinning is
   therefore anchor-based: the client trusts only the embedded issuing intermediate and the CA-family root, so normal
   webpki validation (hostname, dates, signature) still runs but only chains from the pinned CA family pass. Dart
   gets the same anchors through `SecurityContext(withTrustedRoots: false)`. Both sides keep the algorithm in a
   testable SPKI matcher so a wrong/rotated certificate can never be embedded silently.
2. **Pins (base64 SHA-256 SPKI).** Issuing intermediate `Microsoft TLS G2 RSA CA OCSP 04`:
   `Cgcdqp4tWwaW/5zVT0SzM3JVarwR9qZzaApjgFqeVic=`. Backup/root `Microsoft TLS RSA Root G2`:
   `SwPJlmyGOywAipWl7ZJUBwRIx7IZ0oMQL2psW26OKs0=`. Observed from
   `openssl s_client -showcerts` against the deployed host on 2026-12-03; root cross-certificate expires
   2029-06-19, intermediate 2029-06-03.
3. **CORS.** The framework's `HandleCors` is global; its default path filter (`api/*`) never matched the root-level
   routes. Configure paths, origins, methods, headers, max-age and credentials from env.
4. **Rate limits.** `Throttle` keys authenticated requests by account and anonymous ones by IP, and shares counts by
   named bucket, which is exactly the "per IP + per account" requirement.
5. **Android.** `flutter build apk` fails in `url_launcher`'s release lint on this machine, so the release gate is
   `assembleRelease` with lint-vital tasks excluded; minification only affects the release variant.

## Phase 1 - Design

- Pin module API: `spki_sha256(der) -> Option<[u8; 32]>`, `pin_b64`, `anchors() -> Vec<Vec<u8>>` (DER of every
  embedded CA whose SPKI matches a documented pin; fail closed), `is_pinned_host(url) -> bool`.
- Dart API: `pins`, `spkiPinB64(der)`, `pinnedAnchors()`, `pinnedContext()`, `pinnedHost(Uri)`.
- CORS env contract: `WEB_ORIGINS` (comma separated exact origins), `WEB_ORIGINS_DEV` (truthy adds localhost and
  127.0.0.1 patterns).
- Rate-limit budgets: sign-in 10/min/IP, QR create 10/min/IP, QR poll 30/min/IP, QR approve 20/min/account, pair-code
  create 6/min/account, device claim 10/min/IP.
- Body budgets: auth and claim routes 8 KiB, QR create/pair-code 1 KiB.

## Phase 2 - Verification (integrator)

`flutter test test/core/network/pinning_test.dart`, `cargo test -p sora-core --lib pinning::`,
`cargo test -p sorarin-server --test account_isolation_tests`, `--test cors_security_tests`,
`--lib config::`, `--lib http::middleware::security::`, plus the existing suites.

## Risks

- Anchor-based pinning on Rust is CA-family-wide: any intermediate under the pinned root passes. Documented in
  `findings.md`; it still defeats unrelated public CAs and local proxy roots.
- The pinned root cross-certificate expires 2029-06-19; the rotation doc schedules a new pin before then.
