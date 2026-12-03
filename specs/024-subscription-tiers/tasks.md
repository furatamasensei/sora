# Tasks: Subscription Tiers

Server work is in `C:/Users/donny/dev/wt/sorarin-tiers` (path `server/...`); app work is in this worktree.

## Phase 1 - Server foundation

- [X] T001 `server/database/migrations/2026_12_04_000001_subscription_tiers.rs`: `payment_links.tier`, `daily_usage`, `bonuses`.
- [X] T002 `server/src/actions/tiers.rs`: `Tier` and its ids/predicates.
- [X] T003 `server/src/services/tiers.rs`: prices, product ids, quota ratio, model lists, offers.
- [X] T004 `server/src/config/services.rs` + `src/services/overrides.rs`: `TiersEnv`, `TiersOverride`.
- [X] T005 `server/src/actions/records.rs`: daily counters, bonuses, `sub_status_row`, tier on payment links.
- [X] T006 `server/src/actions/play.rs`: `Access::Unlimited`/`Free`, Free fallback, `tier_of`, WIB day.

## Phase 2 - Server behaviour

- [X] T007 `server/src/actions/proxy.rs`: free daily caps, plan budget, model rewrite, speech seconds.
- [X] T008 `server/src/actions/meter.rs`: `requested_model`, `with_model`, `speech_seconds` (+ unit tests).
- [X] T009 `server/src/actions/automations.rs`: plans only, budget by tier.
- [X] T010 `server/src/http/handlers/subscriptions.rs`: `/quota` with tier, free day, models.
- [X] T011 `server/src/http/handlers/payments.rs`: tier-aware options and checkout; webhook applies the checkout tier.
- [X] T012 `server/src/http/middleware/app_tier.rs` + `routes/mod.rs`: one paid-path list, `402 tier_required`.
- [X] T013 `server/ERROR_CODES.md`: `tier_required`, `daily_limit`.

## Phase 3 - App

- [X] T014 `app/lib/features/subscription/data/subscription_repository.dart`: `Quota` (tier/day/models), `TierOffer`, checkout by tier.
- [X] T015 `app/lib/features/subscription/data/play_store.dart`: three products, price/buy per product.
- [X] T016 `app/lib/features/subscription/bloc/subscribe_cubit.dart`: plan selection, Play product, poll until the plan changes.
- [X] T017 `app/lib/features/subscription/view/subscribe_page.dart`: four plan cards, current marked, upgrade note.
- [X] T018 `app/lib/features/subscription/view/{plan_row,model_row,paid_row,tier_badge,usage_row}.dart`.
- [X] T019 `app/lib/features/home/view/widgets/home_drawer.dart`, `settings_page.dart`, `profile_page.dart`: plans row, locked rows, model picker, plan name.
- [X] T020 `app/lib/app/{router,app_cubit,app}.dart`, `core/{model_choice,network/api_client}.dart`: `/plan`, prefetch, daily-limit snackbar, model choice.
- [X] T021 `app/lib/l10n/app_{en,id,ja,pt}.arb` + `l10n/server_errors.dart` + `test/l10n/error_codes.md`.

## Phase 4 - Tests and docs

- [X] T022 `server/tests/tiers_tests.rs`: free day, speech cap, bonus, quota ratio, product → tier, model pick, counters.
- [X] T023 Update `server/tests/{subscriptions_proxy_tests,payments_tests,automations_tests}.rs` for Free-is-a-plan.
- [X] T024 App tests: `subscribe_cubit_test`, `subscribe_page_test`, `paid_row_test`, `subscription_repository_test`.
- [X] T025 `docs/play-billing-setup.md`: three Play products, tier env, Free env.

## Open (owner)

- Create the Play products `sora_max`/`sora_ultra` (steps in `docs/play-billing-setup.md`).
- Create the Xendit plans and Dodo products for Max/Ultra in their sandboxes and set the env ids.
- Set a real `FREE_MODEL` if the default is retired by OpenRouter.