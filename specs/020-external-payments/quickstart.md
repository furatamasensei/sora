# Quickstart: External Payments

## Server (sandbox)

1. Set in `server/.env`: `XENDIT_SECRET_KEY`, `XENDIT_WEBHOOK_TOKEN`, `DODO_API_KEY`,
   `DODO_WEBHOOK_SECRET`, `DODO_PRODUCT_ID`, `PAYMENTS_RETURN_URL`.
2. Point the Xendit webhook at `/payments/xendit/webhook` and Dodo at `/payments/dodo/webhook`.
3. `cargo run` and check `GET /payments` shows both providers available.
4. Buy in sandbox with Xendit's test QR / Dodo's test card; the account becomes active with no app
   restart.

## Manual checks

- Desktop (no subscription): pick a provider, browser opens, pay, app moves on by itself.
- Desktop active: profile shows "Kelola langganan"; cancelling leaves access until the date.
- Desktop active: "Tambah kuota", pay the QR, the bar drops (more budget) within one poll.
- Android: subscribe page is unchanged (Play); no credits row.
- Bad token/signature: 401, account unchanged.
