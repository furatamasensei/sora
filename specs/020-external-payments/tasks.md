# Tasks: External Payments

**Input**: `/specs/020-external-payments/`

## Phase 1: Server foundation

- [x] T001 Add `source` to `subscriptions`; add `payment_links`, `credit_orders`, `payment_events` in `sorarin-payments/server/migrations/001_init.sql`
- [x] T002 Add `CreditOrder` model and `source` on `Subscription` (`server/src/models/`)
- [x] T003 Add records queries: source upsert, latest subscription/source, payment link, event insert, credit order create/find/mark paid (`server/src/actions/records.rs`)
- [x] T004 Add payments config + provider HTTP client with overrides (`server/src/config/services.rs`, `src/services/payments.rs`, `src/services/overrides.rs`, `src/services/mod.rs`)
- [x] T005 Add pure mapping/verification helpers with unit tests (`server/src/actions/payments.rs`)

## Phase 2: US1 — subscribe on desktop (P1)

- [x] T006 Add `GET /payments` options and `POST /payments/checkout` subscription with active guard (`server/src/http/handlers/payments.rs`, `src/routes/mod.rs`)
- [x] T007 Add Xendit subscription session and Dodo checkout creation with opaque payment links (`src/services/payments.rs`)
- [x] T008 Add Xendit/Dodo webhook verification + activation (`handlers/payments.rs`)
- [x] T009 Add integration tests with mocked providers (`server/tests/payments_tests.rs`)
- [x] T010 App: repository payments/checkout/cancel calls (`app/lib/features/subscription/data/subscription_repository.dart`)
- [x] T011 App: desktop provider choice, browser open, quota polling (`bloc/subscribe_cubit.dart`, `view/subscribe_page.dart`)
- [x] T012 App: tests for desktop subscribe flow

## Phase 3: US2 — renewal/cancel/past due (P2)

- [x] T013 Map renewal/cancel/fail events and idempotency (`actions/payments.rs`, `handlers/payments.rs`)
- [x] T014 Add `POST /payments/cancel` and provider cancel calls
- [x] T015 App: profile "Kelola langganan" for Xendit/Dodo with confirmation
- [x] T016 Server + app tests for cancel and past due

## Phase 4: US3 — QRIS credits (P3)

- [x] T017 Add credit pack config, order creation, QRIS creation and status polling
- [x] T018 Settle paid orders into the current period's quota exactly once
- [x] T019 App: credits page with QR + polling, profile entry on desktop only
- [x] T020 Tests for credit settlement and duplicate delivery

## Phase 5: Polish

- [x] T021 Add strings to en/id/ja/pt ARB and regenerate l10n
- [x] T022 Document env vars in `sorarin-payments/README.md`
- [x] T023 Run static checks (flutter analyze touched files, rg) and list test commands in the report
