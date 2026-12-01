# Quickstart: validate 008

## Server (no Google needed)
Tests point the Play API, token endpoint, JWKS and providers at local mocks (pattern: `calendar` tests).
```
cargo test -p sorarin-server subscription
cargo test -p sorarin-server quota
cargo test -p sorarin-server meter
cargo test -p sorarin-server rtdn
```
Expected:
- unsubscribed account → 402 `langganan` on `/notes`, `/v1/openrouter/chat/completions`; 200 on `/quota`.
- mocked subscriptionsv2 ACTIVE with matching `obfuscatedExternalAccountId` → `POST /subscription` 200, gates open;
  mismatched id → 403; token reused by another account → 403.
- metered OpenRouter stream with `usage.cost` 0.0011 → `usage.usd` +0.0011 and the client receives every byte.
- usd ≥ QUOTA_USD → 402 `kuota` with `reset`; `/notes` still 200.
- RTDN with bad JWT → 401; valid voided notification → account 402 on next call.
- `/quota` body has only `aktif`, `persen`, `reset`.

## Core
```
cargo test -p sora-core --lib net
```
`blocked()` returns the lines in `contracts/refusals.md`; OpenRouter's own 402 (no `kode`) → None.

## App
```
cd app && flutter test test/features/subscription test/features/settings
```
Subscribe phase after sign-in when `/quota` says `aktif: false`; Settings shows bar + "37%" for `persen: 37`.

## End to end (after `docs/play-billing-setup.md`)
1. Internal test track build, license tester account → buy `sora_bulanan` (test card) → app opens.
2. Ask Sora a few questions → Settings percent rises.
3. Play Console: refund the order → within 1 minute the app returns to the subscribe screen.
