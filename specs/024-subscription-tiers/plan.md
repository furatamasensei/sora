# Implementation Plan: Subscription Tiers

**Spec**: `specs/024-subscription-tiers/spec.md` · **Branch**: `024-subscription-tiers` · **Repos**: Sora
(`core`/`app`) and Sorarin (`server`)

## What changes

| Layer | File | Change |
| --- | --- | --- |
| Server | `src/actions/tiers.rs` | New: `Tier` (free/pro/max/ultra), `paid()`, `picks_model()`. |
| Server | `src/services/tiers.rs` | New: prices and product ids per provider, `quota_usd`, `model_for`, `offers`. |
| Server | `src/config/services.rs` | New `TiersEnv` (`TIER_*`, `PLAY_PRODUCT_*`, `XENDIT_*_PLAN_IDR`, `DODO_*PRODUCT_ID`, `FREE_*`, `STRONG_MODELS`). |
| Server | `src/actions/play.rs` | `Access` gains `Unlimited` (team) and Free for "no paid period"; `tier_of`; WIB day helper. |
| Server | `src/actions/records.rs` | `daily_get/take_message/add_audio`, `bonus_active/put`, `sub_status_row`, `payment_link` keeps the tier. |
| Server | `src/actions/proxy.rs` | Free caps, plan budget, model rewrite (`meter::with_model`), speech seconds. |
| Server | `src/actions/automations.rs` | Plans only; budget by tier. |
| Server | `src/http/handlers/subscriptions.rs` | `/quota` returns tier, free day, models. |
| Server | `src/http/handlers/payments.rs` | Checkout takes a tier, refuses a downgrade, options list the four plans; webhook applies the checkout tier. |
| Server | `src/http/middleware/app_tier.rs` | One list of paid paths, `402 tier_required`. |
| Server | `database/migrations/2026_12_04_000001_subscription_tiers.rs` | `payment_links.tier`, `daily_usage`, `bonuses`. |
| App | `features/subscription/data/*` | `Quota` carries the tier/day/models; `PaymentOptions` carries the four plans; Play per product. |
| App | `features/subscription/bloc/subscribe_cubit.dart` | Plan chosen, Play product by plan, checkout by plan. |
| App | `features/subscription/view/*` | Plans page (four cards, current marked, upgrades only), plan row, model row, paid row + badge, usage row with tier. |
| App | `app/*`, `core/*` | Plans route, daily-limit snackbar, model choice, payments prefetch. |
| Docs | `docs/play-billing-setup.md` | Three products, tier env, Free env, cost note. |

## Decisions taken where the brief was silent

1. Pro's price is `DODO_PLAN_USD` (10) because that is the only already-configured USD price; the Play price stays
   what the owner sets in the console. The quota ratio is the USD ratio.
2. A closed subscription that ended is Free again; only `on_hold`/`revoked` lock. A refund must not silently turn
   into a free account.
3. Free chat messages are counted per attempt (a failed upstream call still spends the message): simpler and it
   cannot be abused by making the provider fail.
4. Speech counting uses the provider's reported seconds (`usage.seconds`/`duration`), else the upload length at
   16 kHz mono, at least 10 s (the same rule the meter uses for money).
5. The referral bonus is a `bonuses` table row; the referral UI is out of scope.
6. Upgrades are allowed mid-period; the new row (later expiry) wins. Downgrades stay with the provider.
7. The daily counter day is WIB, like `reset`, so both dates agree.
8. Max/Ultra model choice is stored per device (`SharedPreferences`) and sent with each call; the server re-validates
   it, so a stale or forged value cannot buy a model.

## Risks

- A provider whose tier product is missing (Dodo Max, say) must report itself unavailable for that plan, not fall
  back to Pro's product: covered by the checkout readiness check and tested at the options level.
- Xendit does not echo our product id on every recurring event; the tier therefore travels with the checkout
  reference, which Xendit keeps in the plan's `reference_id`.
- The server test suite runs with `FREE_SUBS=*` by default; every tier test sets `free_subs = []`.

## Verification (root runs these; subagents do not)

- `cargo test -p server --test tiers_tests`
- `cargo test -p server --test subscriptions_proxy_tests`
- `cargo test -p server --test payments_tests`
- `cargo test -p server --test automations_tests`
- `cargo test -p server --test integrations_tests`
- `cd app && flutter gen-l10n && flutter analyze lib/features/subscription lib/features/home lib/features/settings lib/features/auth lib/app lib/core`
- `cd app && flutter test test/features/subscription test/l10n`