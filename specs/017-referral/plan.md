# Implementation Plan: Referral with Extra Quota

**Spec**: `specs/017-referral/spec.md` · **Branch**: `017-referral` · **Repos**: Sora (`app`) and Sorarin
(`server`)

## What changes

| Layer | File | Change |
| --- | --- | --- |
| Server | `database/migrations/2026_12_04_000002_referral.rs` | `bonuses.stacks`, `accounts`, `referrers`, `referrals`. |
| Server | `src/models/{account,referrer,referral,bonus}.rs` | The four tables as typed models. |
| Server | `src/actions/referral.rs` | New: `code_for`, `info`, `redeem`, `qualify` (the reward), plus the cap. |
| Server | `src/actions/records.rs` | `account_seen/created`, code read/write, referral row read/claim, `bonus_grant/stacks`. |
| Server | `src/services/tiers.rs` | `with_bonus(quota, messages, stacks)` = 1 + 0.5 × stacks. |
| Server | `src/http/handlers/subscriptions.rs` | `/quota` carries `bonus`; Play `store` calls `qualify`. |
| Server | `src/jobs/sync_play_subscription.rs` | Calls `qualify` after an active row is stored. |
| Server | `src/http/handlers/payments.rs` | `apply_change` calls `qualify` for an active row. |
| Server | `src/http/handlers/referral.rs` | New: `show`, `store` (the redeem). |
| Server | `src/http/handlers/auth.rs` | Records the first sign-in. |
| Server | `src/routes/mod.rs` | `GET /referral`, `POST /referral/redeem` (account rate limit). |
| Server | `src/http/middleware/rate.rs` | `referral_redemptions`: 10 an hour per account. |
| Server | `ERROR_CODES.md`, `src/actions/proxy.rs`, `src/actions/automations.rs` | Bonus stacks in the budget. |
| App | `features/referral/data/referral_repository.dart` | `ReferralInfo`, `fetch`, `redeem`, memory snapshot. |
| App | `features/referral/bloc/referral_cubit.dart` | Load, redeem, refusal. |
| App | `features/referral/view/referral_page.dart` | Code, copy, stats, entry field, in the app's group style. |
| App | `features/auth/view/profile_page.dart` | "Ajak teman" row. |
| App | `features/subscription/data/subscription_repository.dart` | `Quota.bonus`. |
| App | `features/subscription/view/usage_row.dart` | "+50% bonus referral" under the bar. |
| App | `app/{router,app,services}.dart` | `/referral` route, repository provider. |
| App | `l10n/app_{en,id,ja,pt}.arb`, `l10n/server_errors.dart`, `test/l10n/error_codes.md` | New strings and codes. |

## Decisions taken where the brief was silent

1. The code is generated lazily on the first `GET /referral` and stored, so an account that never opens the page
   never consumes a code; a collision retries with a fresh code.
2. Account creation is the first sign-in: a small `accounts(sub, created)` row is written by `POST /auth/google`;
   an account that signs in for the first time after this deploy starts its seven days then (the spec's edge case).
3. Bonus stacks live in the existing `bonuses` row (`stacks`), and the row's `until` is the period end, so a new
   period resets the count with no scheduler: an inviter's paid period end is their subscription expiry, a Free
   inviter's is the end of the current WIB day.
4. The inviter's reward is granted for the period they are on when the friend pays, not when the code was entered.
5. The reward is claimed with one guarded `UPDATE referrals SET rewarded = ... WHERE rewarded = 0`, so a Play call
   and its RTDN (or a webhook replay) can never grant twice.
6. `GET /quota` gains `bonus` (0-3 stacks); the app turns that into "+50%" and the percent already uses the bigger
   budget.
7. Code entry lives on the referral page, opened from the profile; onboarding is untouched.
8. Sharing copies a localized invite text with the code: no share plugin is installed in the app, which the brief
   allowed ("else copy").
9. Redemption attempts are limited per account (10 an hour) through the existing account-keyed rate middleware.

## Risks

- The seven-day window depends on `accounts.created`; a token minted by `token:issue` has no sign-in history, so
  the first `GET /referral` starts it (documented, not a production path).
- Bonuses are period-bound by `until`; an account that upgrades mid-period keeps the same expiry, so its stacks
  carry across the upgrade, which is the intended "current period" reading.
- `/quota` is compared exactly in one existing test; it is updated with the new field.

## Verification (root runs these; subagents do not)

- `cargo test -p sorarin-server --test referral_tests`
- `cargo test -p sorarin-server --test tiers_tests`
- `cargo test -p sorarin-server --test subscriptions_proxy_tests`
- `cargo test -p sorarin-server --test payments_tests`
- `cd app && flutter gen-l10n && flutter analyze lib/features/referral lib/features/subscription lib/features/auth lib/app lib/core`
- `cd app && flutter test test/features/referral test/features/subscription test/l10n`
