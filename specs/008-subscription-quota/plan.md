# Implementation Plan: Langganan Bulanan + Kuota Pemakaian AI

**Branch**: `008-subscription-quota` | **Date**: 2026-12-01 | **Spec**: [spec.md](spec.md)
**Design Doc**: [2026-12-01-subscription-quota-design.md](../../docs/superpowers/specs/2026-12-01-subscription-quota-design.md)

## Summary

Google Play subscription gates every signed-in server route (`402 {"kode":"langganan"}`), verified against the Play
Developer API (`subscriptionsv2`) with a service account and kept current by RTDN (Pub/Sub push → `POST /play/rtdn`).
The `/v1/{provider}` proxy meters the real cost of each AI call (OpenRouter `usage.cost`, Groq audio duration,
Tavily per search) into a per-account, per-period total and refuses AI with `402 {"kode":"kuota","reset":…}` once it
reaches `QUOTA_USD` (default 4.82). `GET /quota` returns only `aktif`, `persen`, `reset`. The app gets a subscribe
phase after sign-in (`in_app_purchase`), a usage row in Settings (bar + percent), and every device (phone, desktop,
glasses) turns the two refusals into one plain Indonesian line via a shared helper in `core`.

## Technical Context

**Language/Version**: Rust 2021 (`server`, `core`, `host`, `firmware`, `app/native/hub`), Dart 3 / Flutter (`app`)
**Primary Dependencies**: existing (`axum`, `reqwest` stream, `jsonwebtoken` for RS256 service-account JWT and Pub/Sub
OIDC verification, `sha2`, `tokio-postgres`, `flutter_bloc`, `dio`, `go_router`). New: `futures-util` in `server`
(already in the workspace through axum/reqwest, to tap the streamed reply) and `in_app_purchase` in `app` (Google's
official Play Billing plugin; no alternative in the codebase).
**Storage**: Postgres (Neon): new `subscriptions` and `usage` tables appended to `server/migrations/001_init.sql`.
**Testing**: `cargo test -p sorarin-server` scoped to `subscription`, `quota`, `meter`, `rtdn` tests (Play API, token
endpoint and upstream providers pointed at local mocks, as `calendar` tests do); `cargo test -p sora-core --lib net`;
`flutter test test/features/subscription test/features/settings`.
**Target Platform**: Android (purchase), Windows/macOS desktop (locked screen only), glasses ESP32 (spoken refusal).
**Project Type**: Multi-device client (`app` + `core` + hub + `firmware`) + Rust `server`.
**Performance Goals**: gate check adds no DB read on the hot path within 60 s (in-memory cache like `paired_cache`);
streaming replies keep streaming (metering taps the stream, never buffers it).
**Constraints**: no openssl/native-tls (Android build via workspace-hack); provider and Play keys only on the server;
plain Indonesian for every user-facing line; arm64-only phone builds; Cargo `-j` stays 2.
**Scale/Scope**: tens of accounts at launch; one product (`sora_bulanan`).

## Constitution Check

| Principle | Status |
|---|---|
| I. Evidence | Prices and per-turn costs measured 2026-12-01 (OpenRouter `usage.cost` samples, Groq/Tavily/Play live pages). Metering accuracy is proven by a test comparing recorded vs provider-reported cost (SC-002). |
| II. Smallest change | Reuses `require_caller`, the `paired_cache` pattern, the `calendar` mock-base pattern, `jsonwebtoken` + Google JWKS from sign-in, `AppPhase` routing. Two dependencies added, both justified above. |
| III. Privacy | Play service-account key and provider keys stay on the server. `obfuscatedAccountId` is a SHA-256 of the account `sub`, not the email. Usage stores only a number per period. |
| IV. One codebase | The refusal → Indonesian line mapping lives once in `core` (`net::blocked`) and is used by phone hub, host and firmware. |
| V. Plain Indonesian | Refusals become "Langganan kamu belum aktif…" / "Kuota Sora bulan ini habis, terisi lagi tanggal …"; no codes, statuses or service names. |
| Cost constraints | Paid APIs: one real sample per call type was run before the totals (see research). |

Gate: PASS. Bent: none.

## Project Structure

### Documentation (this feature)

```text
specs/008-subscription-quota/
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/
│   ├── server-api.md
│   └── refusals.md
└── tasks.md            (/speckit-tasks)
docs/play-billing-setup.md   (owner-only Play Console steps)
```

### Source Code (repository root)

```text
server/
├── migrations/001_init.sql     # + subscriptions, usage
├── src/main.rs                 # routes split: gated vs /subscription,/quota; /play/rtdn public; require_subscription layer; state (play cfg, sub cache, FREE_SUBS, QUOTA_USD)
├── src/play.rs                 # NEW: service-account token, subscriptionsv2 get/acknowledge, POST /subscription, POST /play/rtdn, GET /quota
├── src/meter.rs                # NEW: cost of a reply (OpenRouter JSON/SSE, Groq duration, Tavily), stream tap
├── src/proxy.rs                # opencode + groq chat closed
└── src/db.rs                   # subscription + usage queries
core/src/
├── net.rs                      # blocked(err) -> Option<String> (Indonesian line, reset date)
├── agent.rs                    # non-2xx error keeps the body (kode/reset)
└── speech.rs                   # transcribe_file uses verbose_json
app/native/hub/src/actors/phone/mod.rs   # speak/show net::blocked line on Err
host/src/assistant.rs, host/src/hub.rs    # same on desktop
firmware/src/engine.rs                    # same on glasses
app/lib/
├── app/app_cubit.dart, app/router.dart   # AppPhase.subscribe after sign-in; 402 langganan → subscribe
├── features/subscription/                # NEW: repository (in_app_purchase + /subscription, /quota), cubit, subscribe page
└── features/settings/view/settings_page.dart  # "Pemakaian" row: LinearProgressIndicator + NN%
```

**Structure Decision**: existing multi-device layout; server logic in two new modules (`play`, `meter`), one new
Flutter feature folder (`subscription`), everything else edits in place.

## Complexity Tracking

None.
