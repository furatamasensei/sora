# Analysis: 021-security-hardening

Cross-checked spec.md, plan.md, tasks.md and the code in both worktrees.

| Requirement | Task | Where | Status |
|-------------|------|-------|--------|
| FR-001 app trusts only the pinned CA family | T004, T005 | `app/lib/core/network/pinning.dart`, `api_client.dart` | covered |
| FR-002 core pins only the deployed host | T001-T003 | `core/src/pinning.rs`, `ureq_http.rs` | covered |
| FR-003 SPKI pins, rotation doc, test | T006, T008 | `pinning.rs`, `docs/cert-pinning.md` | covered |
| FR-004 http/localhost never pinned | T001, T004 | both `isPinnedHost` | covered |
| FR-005 CORS from config | T014, T015 | `server/src/config/mod.rs`, `cors_security_tests.rs` | covered |
| FR-006 security headers | T016 | `http/middleware/security.rs` | covered |
| FR-007 rate limits | T017 | `routes/mod.rs`, `rate_limit_tests.rs` | covered |
| FR-008 body limits | T017 | `routes/mod.rs` | covered |
| FR-009 per-account isolation | T018 | `account_isolation_tests.rs` (9 stores) | covered |
| FR-010 constant-time secrets | T019 | `qr_logins.rs` | covered |
| FR-011 no secrets in logs | T020 | `monitoring.rs` review | covered, no change needed |
| FR-012 Android release hardening | T009-T013 | gradle, proguard, manifest, `secure_screen.dart` | covered |
| FR-013 exported components | T012 | `AndroidManifest.xml` audit | covered, nothing to remove |
| FR-014 audit recorded | T022, T023 | `findings.md` | covered, dependency scan blocked |

## Notes

- Stale wording: plan.md says the qr-poll budget is 30/min; the implementation (and the 2 s client poll) settled on
  60/min. The route comment carries the reason.
- The spec asks for a "pin matcher test" in both languages; both exist and also guard the embedded PEMs.
- No task contradicts the constitution (no new paid service, no OpenSSL dependency, no user-data change).
