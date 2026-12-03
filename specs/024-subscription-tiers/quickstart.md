# Quickstart: Subscription Tiers

## Server (Sorarin worktree, `server/`)

```sh
# one build + only the affected test files, from the repo root
cargo test -p server --test tiers_tests
cargo test -p server --test subscriptions_proxy_tests
cargo test -p server --test payments_tests
cargo test -p server --test automations_tests
```

Manual checks with a running server (`EMBEDDED_WORKER=false`, `QUEUE_CONNECTION=sync`):

1. Sign in with an account that never paid. `GET /quota` → `tingkat: "free"`, `batas_harian.sisa: 30`.
2. `POST /v1/openrouter/chat/completions` with `{"model":"anthropic/claude-haiku-5.5", ...}` → OpenRouter receives
   the `FREE_MODEL` (check the server log or the provider dashboard).
3. Repeat 30 times in one day → the next call answers `402 daily_limit` with `jenis: "pesan"` and tomorrow's date.
4. `POST /automations` → `402 tier_required`; `GET /automations` → `402 tier_required`.
5. `POST /payments/checkout {"provider":"xendit","jenis":"langganan","tingkat":"max"}` → the hosted page charges the
   Max IDR price; the signed webhook stores `tingkat: "max"` on `/quota`.

## App

```sh
cd app
flutter gen-l10n            # needed after the new ARB keys
flutter analyze lib/features/subscription lib/features/home lib/features/settings lib/features/auth lib/app lib/core
flutter test test/features/subscription test/l10n
```

On a device: sign in with an account without a subscription — the app opens; Settings → Paket shows "Free", the
menu's Integrations and Automations rows show a **Pro** pill and open the plans page; Settings → Paket opens the
four plans with the current one marked.

## Play Console (owner)

See `docs/play-billing-setup.md` section 3: create `sora_bulanan`, `sora_max` and `sora_ultra` (monthly,
auto-renewing) and set `PLAY_PRODUCT_*` if the ids differ.