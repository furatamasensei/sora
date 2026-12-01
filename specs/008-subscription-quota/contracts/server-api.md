# Server API: 008

All JSON. "Signed in" = `Authorization: Bearer <session or device token>` (`require_caller`).

## POST /subscription (signed in, not gated)
Request: `{"purchase_token": "…", "product_id": "sora_bulanan"}`
- Verifies with subscriptionsv2, checks `obfuscatedExternalAccountId == sha256hex(sub)` and that the token is not
  stored for another account, upserts, acknowledges if pending.
- 200 → same body as `GET /quota`.
- 403 `{"error": "pembelian ini milik akun lain"}`.
- 502 `{"error": "lagi nggak bisa cek ke Google Play, coba lagi"}` (Google unreachable / non-2xx).

## GET /quota (signed in, not gated)
200 `{"aktif": true, "persen": 37, "reset": "2026-12-31"}`; not subscribed: `{"aktif": false, "persen": 0, "reset": null}`.
`FREE_SUBS` accounts: `{"aktif": true, "persen": 0, "reset": null}`. Never contains money, tokens or model names.

## POST /play/rtdn (public, Pub/Sub push)
- `Authorization: Bearer <Google OIDC JWT>`; invalid → 401, nothing changes.
- Body: `{"message": {"data": "<base64 JSON>", …}, "subscription": "…"}`; data carries
  `subscriptionNotification.purchaseToken` or `voidedPurchaseNotification.purchaseToken`.
- 200 after verification, whether or not the token is known.

## Every other signed-in route (gated)
Not subscribed (and not in `FREE_SUBS`): `402 {"error": "langganan tidak aktif", "kode": "langganan"}`.

## /v1/{provider}/{path} (gated + quota)
- Open paths: `openrouter/chat/completions`, `groq/audio/transcriptions`, `tavily/search`. Others 404.
- Quota reached: `402 {"error": "kuota habis", "kode": "kuota", "reset": "2026-12-31"}`.
- Otherwise forwarded as today (streaming preserved); cost recorded after the reply.
