# Server API: External Payments

All authenticated calls use the existing session bearer token. Error bodies keep the existing shape
`{"error": "<English>", "code": "<lower_snake>"}`.

## GET /payments

```json
{
  "aktif": true,
  "sumber": "play",
  "kelola": false,
  "xendit": { "tersedia": true, "harga_idr": 165000 },
  "dodo": { "tersedia": false, "harga_usd": 10.0 },
  "kredit": [ { "idr": 25000, "usd": 1.5 } ]
}
```

`sumber` is play, xendit, dodo or null (no row). `kredit` is empty when Xendit is not configured.
Available on locked accounts (the subscribe page needs it).

## POST /payments/checkout

Subscription:
```json
{ "provider": "xendit", "jenis": "langganan" }
```
200: `{ "url": "https://checkout..." }`
409 `already_active` when the account is active on any source.
503 `provider_unavailable` when that provider has no keys.
502 `provider_unreachable` when the provider call fails.

Credits (active accounts only):
```json
{ "provider": "xendit", "jenis": "kredit", "idr": 25000 }
```
200: `{ "id": "…", "qr": "000201…", "kedaluwarsa": 1799999999, "usd": 1.5 }`
409 `not_active` when the account has no paid period; 400 `unknown_pack`.

## GET /payments/credits/{id}

Owner only. When pending and Xendit is reachable, asks Xendit for the QR status and settles if paid.
```json
{ "status": "menunggu", "qr": "000201…", "kedaluwarsa": 1799999999, "usd": 1.5 }
```
`status`: menunggu | lunas | kedaluwarsa. 404 `not_found` for another account's order.

## POST /payments/cancel

Cancels the latest Xendit/Dodo subscription at period end.
200: `{ "ok": true }`; 409 `no_external_subscription`.

## POST /payments/xendit/webhook

Header `x-callback-token` must equal `XENDIT_WEBHOOK_TOKEN` (constant-time). Body is Xendit's
callback JSON (`event`, plan/cycle or `qr_code`). 401 on a bad token. 200 for handled, unknown and
duplicate events (Xendit retries non-2xx).

## POST /payments/dodo/webhook

Headers `webhook-id`, `webhook-timestamp`, `webhook-signature` (Standard Webhooks). Signature is
HMAC-SHA256 over `id.timestamp.raw_body` with the base64-decoded secret after `whsec_`; more than
300 s skew is rejected. Same status rules as Xendit.

## Environment

`XENDIT_SECRET_KEY`, `XENDIT_WEBHOOK_TOKEN`, `XENDIT_API` (default https://api.xendit.co),
`XENDIT_PLAN_IDR` (default 165000), `DODO_API_KEY`, `DODO_WEBHOOK_SECRET`,
`DODO_PRODUCT_ID`, `DODO_API` (default https://test.dodopayments.com), `DODO_PLAN_USD`
(default 10), `PAYMENTS_RETURN_URL`, `CREDIT_PACKS` (`idr:usd,...`).
