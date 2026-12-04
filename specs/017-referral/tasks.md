# Tasks: Referral with Extra Quota

Server work is in `C:/Users/donny/dev/wt/sorarin-referral` (paths `server/...`); app work is in this worktree.

## Phase 1 - Server foundation

- [x] T001 `server/database/migrations/2026_12_04_000002_referral.rs`: `bonuses.stacks`, `accounts`, `referrers`, `referrals`.
- [x] T002 `server/src/models/{account,referrer,referral,bonus}.rs` + `models/mod.rs`.
- [x] T003 `server/src/actions/records.rs`: `account_seen/created`, `referrer_code`/`referrer_put`, `referral_of`/`referral_put`/`referral_claim`, `referral_counts`, `bonus_grant`/`bonus_stacks`, `bonuses.stacks` in `bonus_put`.
- [x] T004 `server/src/actions/referral.rs`: `code_for`, `info`, `redeem`, `qualify`, cap 3.

## Phase 2 - Server behaviour

- [x] T005 `server/src/services/tiers.rs`: `with_bonus(quota, messages, stacks)`.
- [x] T006 `server/src/actions/proxy.rs`, `src/actions/automations.rs`: pass the stack count.
- [x] T007 `server/src/http/handlers/subscriptions.rs`: `/quota` `bonus`; Play store qualifies.
- [x] T008 `server/src/jobs/sync_play_subscription.rs`, `src/http/handlers/payments.rs`: qualify after a paid row.
- [x] T009 `server/src/http/handlers/referral.rs` + `src/routes/mod.rs` + `src/http/middleware/rate.rs`.
- [x] T010 `server/src/http/handlers/auth.rs`: `account_seen` on sign-in.
- [x] T011 `server/ERROR_CODES.md`: referral codes.

## Phase 3 - App

- [x] T012 `app/lib/features/referral/data/referral_repository.dart`: `ReferralInfo`, fetch, redeem, snapshot.
- [x] T013 `app/lib/features/referral/bloc/referral_cubit.dart`.
- [x] T014 `app/lib/features/referral/view/referral_page.dart` + pasted invite text.
- [x] T015 `app/lib/features/auth/view/profile_page.dart`: "Ajak teman" row; `app/lib/app/router.dart`: `/referral`; `services.dart`/`app.dart`: provider.
- [x] T016 `app/lib/features/subscription/data/subscription_repository.dart`: `Quota.bonus`.
- [x] T017 `app/lib/features/subscription/view/usage_row.dart`: the bonus line under the bar.
- [x] T018 `app/lib/l10n/app_{en,id,ja,pt}.arb` + `l10n/server_errors.dart` + `test/l10n/error_codes.md`.

## Phase 4 - Tests and docs

- [x] T019 `server/tests/referral_tests.rs`: code, redeem rules, reward, idempotency, cap, free-day bonus, quota percent.
- [x] T020 Update `server/tests/{tiers,subscriptions_proxy}_tests.rs` for the stack signature and the `bonus` field.
- [x] T021 App tests: `test/features/referral/{referral_repository,referral_page}_test.dart`, usage-row bonus.
- [x] T022 Spec artifacts: `specs/017-referral/{spec,plan,data-model,quickstart,tasks}.md`, checklist.
