# Tasks: Security hardening (pinning, CORS, app and server)

Input: design documents in `specs/021-security-hardening/`. Tests are written here and run by the integrator; the
implementing agents run no build or test.

## Phase 1: Certificate pinning (app + core)

- [x] T001 [P] [US1] Add `core/src/pinning.rs` with the SPKI matcher, pin constants, embedded CA filter and
  `is_pinned_host`, and register it in `core/src/lib.rs`.
- [x] T002 [US1] Add the two CA PEMs under `core/src/pins/` (issuing intermediate, CA-family root).
- [x] T003 [US1] Route the deployed host through a pinned `ureq` agent in `core/src/ureq_http.rs`; every other host
  keeps the platform roots.
- [x] T004 [P] [US1] Add `app/lib/core/network/pinning.dart` (pins, SPKI matcher, pinned anchors, host check).
- [x] T005 [US1] Wire the pinned `HttpClient` into `app/lib/core/network/api_client.dart` for the deployed host only.
- [x] T006 [US1] Write `core/src/pinning.rs` unit tests (both embedded CAs match, a foreign certificate is rejected,
  local/plain hosts are not pinned).
- [x] T007 [P] [US1] Write `app/test/core/network/pinning_test.dart` (pins match the embedded PEMs, foreign chain
  rejected, http/localhost not pinned, `pinnedContext` trusts exactly the pinned anchors).
- [x] T008 [US1] Write `docs/cert-pinning.md` (values, rotation, expiry dates).

## Phase 2: Android release hardening (US3)

- [x] T009 [P] [US3] Enable R8 minify + resource shrink for release in `app/android/app/build.gradle.kts`;
  `allowBackup=false`.
- [x] T010 [P] [US3] Add keep rules to `app/android/app/proguard-rules.pro` for Flutter, rinf, secure storage,
  workmanager/foreground task and serialization.
- [x] T011 [US3] Add `network_security_config.xml` (cleartext denied; debug-only localhost exception through a debug
  manifest override that is NOT edited here, only referenced from the main manifest's `android:networkSecurityConfig`).
- [x] T012 [US3] Audit exported components in `AndroidManifest.xml`.
- [x] T013 [US3] Apply `FLAG_SECURE` on the payment QR / secret screens.

## Phase 3: Server hardening (US2, US4)

- [x] T014 [P] [US2] CORS from `WEB_ORIGINS`/`WEB_ORIGINS_DEV` in `server/src/config` (paths, methods, headers,
  max-age, no credentials) + unit tests.
- [x] T015 [US2] Integration tests for allowed/disallowed preflight in `server/tests/cors_security_tests.rs`.
- [x] T016 [P] [US4] Extra security headers middleware in `server/src/http/middleware/security.rs` + test on
  `/health`.
- [x] T017 [US4] Throttle and body limits on the auth/QR/pair/claim routes in `server/src/routes/mod.rs` + a 429 test.
- [x] T018 [US4] Per-store account isolation tests in `server/tests/account_isolation_tests.rs`; fix any leak found.
- [x] T019 [US4] Constant-time secret comparisons where a timing channel exists.
- [x] T020 [US4] Review logs/Sentry for secrets and remove any leak.
- [x] T021 [US4] Session-token lifetime/rotation review recorded in the findings.

## Phase 4: Audit (US5)

- [x] T022 [P] [US5] Scan both repos' tracked files and CI workflows for committed secrets (report, never values).
- [x] T023 [US5] Record ship-the-key decisions, the session review and the dependency-audit result in
  `specs/021-security-hardening/findings.md`.

## Dependencies

- T001 -> T002 -> T003; T004 -> T005; T014 -> T015; T016/T017 before T018's fixes if a route changes.
- T022/T023 after the other code tasks so the audit reflects the final state.

## Parallel

- US1 app branch (T004-T005, T007) runs parallel to the core branch (T001-T003, T006).
- US2 and US4 server work is one writer (same files in `routes/mod.rs`).
- US3 Android work is independent of core/server.

## Implementation notes

- T001-T008 done (commits `ce70f39`, `f492dbb`, `3b83ada` in `feat/security`).
- T009-T013 done (`f492dbb`). The debug cleartext exception lives in `app/src/debug/res/xml/`, never in the debug
  manifest, per the repo rule.
- T014-T021 done in the `sorarin` worktree (six commits, see the report). T018 found no leak.
- T022-T023 done in `findings.md`; the dependency scan could not run (no `cargo audit`, Flutter SDK unreadable in
  the sandbox), recorded there.
