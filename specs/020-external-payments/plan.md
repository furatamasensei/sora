# Implementation Plan: External Payments (Xendit + Dodo)

**Branch**: `feat/payments` | **Date**: 2026-12-03 | **Spec**: [spec.md](./spec.md)

**Input**: Feature specification from `/specs/020-external-payments/spec.md`

## Summary

Add two external, auto-renewing subscription providers (Xendit for IDR, Dodo Payments for USD) to the
existing Play subscription model, with hosted checkout opened from the desktop/web subscribe page and
webhook-driven activation; add Xendit QRIS one-time credit packs that raise the current period's USD
budget. The existing Play path, quota arithmetic, access middleware and `/quota` contract stay
unchanged.

## Technical Context

**Language/Version**: Rust 2021 (server, `sorarin-payments/server`), Dart 3.14 / Flutter (app).

**Primary Dependencies**: laravel-rust (routing, HTTP client, models, config), serde_json, ring
(HMAC for Dodo webhooks), getrandom (opaque references); Flutter: flutter_bloc, url_launcher,
qr_flutter (already in pubspec).

**Storage**: PostgreSQL. Extend `subscriptions` with `source`; add `payment_links`,
`credit_orders`, `payment_events` (idempotency).

**Testing**: Rust integration tests in `server/tests/payments_tests.rs` with an axum mock provider (no
network); Flutter unit/widget tests in `app/test/features/subscription/`.

**Target Platform**: Sorarin server; Flutter desktop (Windows/macOS/Linux) and the future web client.
Android keeps Play only.

**Project Type**: mobile/desktop app + HTTP server.

**Performance Goals**: checkout creation under 2 s p95 excluding provider latency; webhook handling
under 300 ms; polling every 3 s only while a checkout is open.

**Constraints**: no card data stored; no account id or email sent to providers (opaque payment link
only); missing keys degrade to "unavailable", never an error page; webhook handlers must be replay
safe.

**Scale/Scope**: tens of accounts at launch; one plan per provider; three credit packs; two webhook
endpoints and four authenticated endpoints.

## Constitution Check

- **I Evidence**: provider field names are taken from the docs (Xendit sessions/subscription webhooks,
  Dodo checkout + Standard Webhooks); uncertain fields are isolated in the service layer and listed in
  the report.
- **II Smallest change**: reuse `subscriptions`, `usage`, `play::access`, `/quota`, the subscribe
  page and repository; no new state machine.
- **III Privacy**: only an opaque reference leaves the server; providers collect email on their own
  hosted page; no secrets or card data stored.
- **IV One codebase**: the server contract is shared by desktop and the future web client; the
  Flutter UI is the only client built here.
- **V Plain Indonesian**: all new strings are localized; server error codes map through the existing
  error mapping.

## Project Structure

### Documentation (this feature)

```text
specs/020-external-payments/
├── spec.md
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/server-api.md
├── checklists/requirements.md
└── tasks.md
```

### Source Code

```text
sora-payments/
└── app/lib/features/subscription/
    ├── bloc/subscribe_cubit.dart        # desktop provider choice + polling
    ├── bloc/credits_cubit.dart          # QRIS pack, QR state, polling
    ├── data/subscription_repository.dart# /payments calls
    ├── view/subscribe_page.dart         # Play (Android) or providers (desktop)
    ├── view/credits_page.dart           # QR + status
    └── view/usage_row.dart              # unchanged
sorarin-payments/server/
├── migrations/001_init.sql              # source column + 3 tables (idempotent)
├── src/actions/payments.rs              # pure mapping/verification helpers + tests
├── src/services/payments.rs             # Xendit/Dodo HTTP clients, config
├── src/http/handlers/payments.rs        # endpoints + webhooks
├── src/models/subscription.rs           # + source
├── src/models/credit_order.rs
├── src/actions/records.rs               # queries
├── src/routes/mod.rs                    # routes
└── tests/payments_tests.rs
```

**Structure Decision**: keep the server's actions/services/handlers split and the app's feature
folder; the server owns all provider knowledge, the app only shows options and polls.

## Risks

- Xendit subscription-session response/webhook field names (`payment_link_url`, plan/cycle ids,
  `next_cycle_timestamp`) are read from docs but not exercised against sandbox here; the parsing is
  tolerant with fallbacks and the exact names are reported.
- Xendit plan deactivation path (`POST /recurring/plans/{id}/deactivate`) is legacy naming for the new
  subscription plans; if it 404s the cancel endpoint reports failure without changing access.
- Price defaults (IDR 165.000 / USD 10) mirror the Play plan shown in tests; the real Play Console
  price is not in the repo and must be set in env.
