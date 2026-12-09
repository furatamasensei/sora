# Implementation Plan: Dodo-Only Payments on Web and Desktop

**Branch**: `041-dodo-only-payments` (sora and sorarin) | **Date**: 2026-12-09 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/041-dodo-only-payments/spec.md`

## Summary

Remove Xendit and the QRIS credit packs from both repos and leave Dodo as the single web/desktop provider. The
server drops the Xendit client, webhook, config, IDR prices and credit orders; `/payments/options` stops sending
`xendit` and `kredit`, and checkout accepts only `dodo`. The app drops the provider selector, the Credits page and
its route/profile entry, and the Xendit/credit strings. Pure deletion plus small simplifications; no new behaviour.

## Technical Context

**Language/Version**: Rust (sorarin server, Laravel-Rust), Dart/Flutter (sora app, desktop + web + Android)

**Primary Dependencies**: existing only: `laravel` crate, `reqwest`; Flutter `flutter_bloc`, `go_router`

**Storage**: Postgres; tables stay (`credit_orders` is left in place, no destructive migration)

**Testing**: `cargo test --test payments_tests --test tiers_tests` + unit tests in touched modules; `flutter test`
on the subscription and profile tests

**Target Platform**: Azure Container Apps (server); Windows/macOS/Linux desktop, web, Android

**Project Type**: web service + multi-platform app

**Performance Goals**: n/a (removal)

**Constraints**: Android flow (Google Play) must not change; Dodo flow must not change

**Scale/Scope**: ~10 server files, ~8 app files, 4 arb files, 2 docs

## Constitution Check

| Principle | Status |
|-----------|--------|
| I. Evidence Before Conclusions | Pass: production env checked (no `XENDIT_SECRET_KEY`/`XENDIT_WEBHOOK_TOKEN`), so no live Xendit data |
| II. Smallest Complete Change | Pass: deletion only; table left in place instead of a migration |
| III. The Owner's Privacy | Pass: no new data sent anywhere |
| IV. One Codebase, Every Device | Pass: payment logic stays on the server; the app keeps one shared subscribe page |
| V. Plain Indonesian for Users | Pass: strings are removed, none added |

Post-design re-check: unchanged, pass.

## Project Structure

### Documentation (this feature)

```text
specs/041-dodo-only-payments/
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/server-api.md
└── tasks.md             # /speckit-tasks
```

### Source Code

```text
sorarin/server/
├── src/config/services.rs          # drop XENDIT_*, CREDIT_PACKS env
├── src/services/overrides.rs       # drop xendit_* / credit_packs overrides
├── src/services/payments.rs        # drop Xendit client, QRIS, packs; Dodo only
├── src/services/tiers.rs           # drop IDR prices
├── src/actions/payments.rs         # drop xendit_change
├── src/actions/records.rs          # drop credit_order_* / credit_apply; doc comments
├── src/actions/account.rs          # comment mentions only
├── src/models/{mod.rs,credit_order.rs,subscription.rs}  # drop CreditOrder model
├── src/http/handlers/payments.rs   # options/checkout/cancel Dodo only; drop credit_status, xendit_webhook
├── src/routes/mod.rs               # drop the two routes
├── src/testing.rs                  # drop Xendit fakes
├── tests/{payments_tests.rs,tiers_tests.rs}
└── README.md

sora/
├── app/lib/features/subscription/data/subscription_repository.dart  # PaymentOptions: dodo only, no packs
├── app/lib/features/subscription/bloc/subscribe_cubit.dart          # no provider choice
├── app/lib/features/subscription/bloc/credits_cubit.dart            # delete
├── app/lib/features/subscription/view/subscribe_page.dart           # no selector, USD price
├── app/lib/features/subscription/view/credits_page.dart             # delete
├── app/lib/features/auth/view/profile_page.dart                     # drop Credits row
├── app/lib/app/router.dart                                          # drop /credits
├── app/lib/l10n/app_{en,id,ja,pt}.arb + gen-l10n                    # drop credit/Xendit strings
├── app/test/features/subscription/*, app/test/features/auth/profile_page_test.dart
└── docs/play-billing-setup.md
```

**Structure Decision**: two existing repos, each on branch `041-dodo-only-payments`, one PR each; the server PR
merges first so the app never asks for a removed field it needs (the app already tolerates missing keys).

## Complexity Tracking

None.
