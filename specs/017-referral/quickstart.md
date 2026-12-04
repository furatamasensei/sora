# Quickstart: Referral with Extra Quota

## Prerequisites

- Sorarin server with a Postgres test database (`cargo test` creates it) and `SESSION_SECRET`,
  `SETTINGS_KEY`, `GOOGLE_CLIENT_IDS` set as the test harness does.
- Flutter SDK at `C:/Users/donny/dev/flutter`.

## Server checks (root)

1. `cd C:/Users/donny/dev/wt/sorarin-referral/server && cargo test -p sorarin-server --test referral_tests`
   - codes are minted once and unique;
   - a code is refused when it is unknown, one's own, already used, or past the seven-day window;
   - a verified Play purchase grants one stack to both sides, and a second event grants none;
   - the inviter stops at three stacks while the friend still counts.
2. `cargo test -p sorarin-server --test tiers_tests` (the bonus changes the sized allowance).
3. `cargo test -p sorarin-server --test subscriptions_proxy_tests` and `--test payments_tests` (quota fields, external
   payment path).

## App checks (root)

1. `cd app && flutter gen-l10n && flutter analyze lib/features/referral lib/features/subscription lib/features/auth lib/app lib/core`
2. `flutter test test/features/referral test/features/subscription test/l10n`

## Manual walk (phone, after the root's build)

1. Profile → "Ajak teman": the code shows and "Salin kode" copies the invite text.
2. On a second account inside seven days, the same page accepts the code once and then shows it, with no field.
3. Buy a plan on the second account: both accounts' usage rows show "Bonus referral +50%".
