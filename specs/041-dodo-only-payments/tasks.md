# Tasks: Dodo-Only Payments on Web and Desktop

**Input**: `specs/041-dodo-only-payments/` (plan.md, spec.md, research.md, data-model.md, contracts/server-api.md)

Tests: existing tests are adjusted (removed Xendit/credit cases), no new test suites.

## Phase 1: Setup

- [X] T001 Create branch `041-dodo-only-payments` in `C:\Users\donny\dev\sorarin` off `main`

## Phase 2: Foundational (server: Xendit and packs out of config)

- [X] T002 Remove `XENDIT_SECRET_KEY`, `XENDIT_WEBHOOK_TOKEN`, `XENDIT_API`, `XENDIT_PLAN_IDR`, `XENDIT_MAX_PLAN_IDR`, `XENDIT_ULTRA_PLAN_IDR`, `CREDIT_PACKS` fields in sorarin/server/src/config/services.rs (contracts/server-api.md settings list)
- [X] T003 [P] Remove `xendit_*` and `credit_packs` overrides in sorarin/server/src/services/overrides.rs
- [X] T004 Remove the Xendit client (`XENDIT_API`, `xendit_ready`, `xendit_auth`, `xendit_subscription`, `xendit_qr*`, `xendit_cancel`, `verify_xendit`), `Pack`/`parse_packs`/`DEFAULT_CREDIT_PACKS` and the `xendit` flag of `post` in sorarin/server/src/services/payments.rs, with their unit tests
- [X] T005 [P] Remove IDR prices (`price_idr` and the `xendit_*_idr` inputs) in sorarin/server/src/services/tiers.rs (data-model.md Plan price)

## Phase 3: User Story 1 - Subscribe with Dodo only (P1)

**Independent test**: subscribe page in id and en shows no selector and opens the Dodo checkout.

- [X] T006 [US1] `GET /payments/options` returns only `dodo` (no `xendit`, no `kredit`); `POST /payments/checkout` accepts only `provider: dodo` (else 400 `unknown_provider`); `POST /payments/cancel` Dodo only, in sorarin/server/src/http/handlers/payments.rs (contracts/server-api.md)
- [X] T007 [P] [US1] `PaymentOptions` keeps only `dodo` (drop `xendit`, `packs`, `CreditPack`, `defaultProvider`, `buyCredits`, `credit`) in sora/app/lib/features/subscription/data/subscription_repository.dart
- [X] T008 [US1] Drop the provider choice from sora/app/lib/features/subscription/bloc/subscribe_cubit.dart; checkout always uses `dodo`
- [X] T009 [US1] Remove the Xendit/Dodo selector and IDR price in sora/app/lib/features/subscription/view/subscribe_page.dart; show the Dodo USD price; unavailable message when Dodo is not available
- [X] T010 [P] [US1] Update sora/app/test/features/subscription/subscribe_cubit_test.dart, subscribe_page_test.dart, subscription_repository_test.dart to Dodo only

## Phase 4: User Story 2 - No Xendit or credit packs anywhere (P2)

**Independent test**: no Credits page/entry; Xendit webhook and credit status routes 404.

- [X] T011 [US2] Remove `xendit_webhook`, `credit_status`, `settle_credit`, the credit branch of checkout and credit helpers in sorarin/server/src/http/handlers/payments.rs
- [X] T012 [US2] Remove the `/payments/xendit/webhook` and `/payments/credits/{id}` routes in sorarin/server/src/routes/mod.rs
- [X] T013 [P] [US2] Remove `xendit_change` and its test in sorarin/server/src/actions/payments.rs
- [X] T014 [US2] Remove `credit_order_*` and `credit_apply` in sorarin/server/src/actions/records.rs; the "Kelola langganan" row query returns Dodo rows only; delete sorarin/server/src/models/credit_order.rs and its export in models/mod.rs; stop creating `credit_orders` in the schema string (table left in place, research.md); update source comments in models/subscription.rs and actions/account.rs (data-model.md Subscription.source)
- [X] T015 [P] [US2] Remove Xendit fakes in sorarin/server/src/testing.rs and Xendit/credit cases in sorarin/server/tests/payments_tests.rs and tests/tiers_tests.rs
- [X] T016 [P] [US2] Delete sora/app/lib/features/subscription/view/credits_page.dart and bloc/credits_cubit.dart, plus test/features/subscription/credits_page_test.dart and credits_cubit_test.dart
- [X] T017 [US2] Remove the `/credits` route in sora/app/lib/app/router.dart and the Credits row in sora/app/lib/features/auth/view/profile_page.dart; update test/features/auth/profile_page_test.dart
- [X] T018 [US2] Remove credit/Xendit/QRIS strings from sora/app/lib/l10n/app_{en,id,ja,pt}.arb and run `flutter gen-l10n`

## Phase 4b: User Story 3 - billed once (P1)

- [X] T022 [US3] Dodo checkout refuses an account whose active plan is billed through Google Play (409 `other_platform`) in sorarin/server/src/http/handlers/payments.rs; test in sorarin/server/tests/payments_tests.rs
- [X] T023 [US3] `billedElsewhere` in sora/app/lib/features/subscription/bloc/subscribe_cubit.dart; notice + disabled cards in view/subscribe_page.dart; `planElsewherePlay`/`planElsewhereWeb` in the four arbs; tests in test/features/subscription

## Phase 5: Polish

- [X] T019 [P] Docs: Dodo only in sora/docs/play-billing-setup.md and sorarin/README.md (no Xendit settings)
- [X] T020 `rg -i "xendit|qris|credit_order|CREDIT_PACKS"` over both repos' code is empty (finance `kredit` excepted); `git diff --check`
- [X] T021 PR gate: `cargo check` + `cargo test --test payments_tests --test tiers_tests` + touched unit tests (sorarin); `flutter analyze` + `flutter test test/features/subscription test/features/auth/profile_page_test.dart` (sora)

## Dependencies

- Phase 2 → US1 server (T006) → US2 server (T011–T015). App tasks (T007–T010, T016–T018) only need the contract,
  not the server code. Server PR merges before the app PR.

## Parallel

- Server (T002–T006, T011–T015) and app (T007–T010, T016–T018) run in parallel: separate repos, one owner each.

## Strategy

- MVP = US1; US2 lands in the same PRs since it is deletion in the same files.
