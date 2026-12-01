# Research: 008 Langganan + Kuota

All prices fetched 2026-12-01; per-call costs measured with real requests the same day.

## R1. Payment channel
- **Decision**: Google Play Billing, one auto-renewing product `sora_bulanan`.
- **Rationale**: Play Payments policy §2 requires Play Billing for subscriptions unlocking app features; external
  offers are EEA-only; user choice billing needs a registered business and still Play Billing. Play fee for
  auto-renewing subscriptions in "remaining markets" (Indonesia) is 15% until the Rest-of-World rollout (30 Sep 2027).
- **Alternatives**: Dodo Payments (MoR, ~6% + $0.40 on a $10 non-US card) outside Play; Play + Dodo (policy violation).

## R2. Budget
- **Decision**: `QUOTA_USD` default 4.82 per account per subscription period.
- **Rationale**: $10 − 15% = $8.50; profit 30% of cost → cost cap $8.50/1.3 = $6.54; Azure Container Apps
  (0.25 vCPU, 0.5 GiB, always on beyond the 200 h free grant) $17.17/month ÷ 10 accounts = $1.72 → $4.82.
- Measured costs: voice turn ≈ $0.0030 (STT $0.00031 + Haiku 5.5 ≤ $0.002 + gpt-audio-mini $0.00067 for 8.1 s);
  typed message ≈ $0.0014 avg (8-message session $0.01119); photo reader call $0.00036; 3-page scanned PDF $0.00061;
  Tavily $0.008/basic search.

## R3. Verifying a purchase
- **Decision**: `GET https://androidpublisher.googleapis.com/androidpublisher/v3/applications/{package}/purchases/subscriptionsv2/tokens/{token}`
  with an OAuth token from a service account (JWT RS256 signed with `jsonwebtoken`, `grant_type=urn:ietf:params:oauth:grant-type:jwt-bearer`,
  scope `https://www.googleapis.com/auth/androidpublisher`, cached until 60 s before expiry). Acknowledge with
  `POST …/purchases/subscriptions/{productId}/tokens/{token}:acknowledge` when `acknowledgementState` is pending
  (unacknowledged purchases are refunded by Google after 3 days).
- Fields used: `subscriptionState`, `lineItems[0].expiryTime`, `lineItems[0].productId`,
  `externalAccountIdentifiers.obfuscatedExternalAccountId`, `acknowledgementState`.
- **Active** = `SUBSCRIPTION_STATE_ACTIVE`, `SUBSCRIPTION_STATE_IN_GRACE_PERIOD`, or `SUBSCRIPTION_STATE_CANCELED`
  with `expiryTime` in the future. Everything else (ON_HOLD, PAUSED, EXPIRED, PENDING, revoked) = not active.
- Base URLs (`PLAY_API`, token endpoint) are fields in state so tests point them at a mock, as `calendar` does.
- **Alternatives**: client-only check (forgeable); v1 `purchases.subscriptions.get` (deprecated in favour of v2).

## R4. Binding a purchase to an account
- **Decision**: app buys with `obfuscatedAccountId` = hex SHA-256 of the account `sub` (in_app_purchase:
  `PurchaseParam.applicationUserName`). Server rejects (403) a token whose `obfuscatedExternalAccountId` differs,
  or a token already stored for another `sub`.

## R5. Period and reset
- **Decision**: the usage period is keyed by the subscription's current `expiryTime` (period end). A renewal moves
  `expiryTime` forward, so the next call lands in a new `usage` row at 0. `reset` shown to the user = that expiry date (WIB).
- **Rationale**: subscriptionsv2 has no "current period start" field; the expiry changes exactly at each renewal.
- Missed RTDN safety net: when the stored expiry has passed but state was active, the gate refetches from Google once.

## R6. Real-time notifications
- **Decision**: Pub/Sub push subscription → `POST /play/rtdn`, outside `require_caller`. Verify `Authorization: Bearer`
  OIDC JWT with Google's JWKS (the same keys sign-in already caches), `aud` = `RTDN_AUDIENCE`, `email` =
  `RTDN_PUSH_SA`, `email_verified`. Decode `message.data` (base64 JSON); for `subscriptionNotification` or
  `voidedPurchaseNotification` refetch that token from subscriptionsv2 and upsert (voided → state `revoked`).
  Tokens not yet linked to an account are ignored. Always 200 after verification (Pub/Sub retries otherwise).
- Clears the in-memory gate cache for that `sub`, so SC-004 (≤ 1 min) holds.

## R7. Metering
- **OpenRouter** `chat/completions`: server sets `usage.include = true` in the JSON body. Non-stream: read
  `usage.cost` from the reply. Stream: tap the byte stream (futures-util `StreamExt::map`), split SSE `data:` lines,
  record `usage.cost` from the chunk that carries it; bytes pass through unchanged.
- **Groq** `audio/transcriptions`: `max(10, duration)` s × $0.111/3600 from the reply's `duration`
  (`verbose_json`). Client `transcribe_file` switches to `verbose_json` (it only reads `text`, still present).
  No `duration` → bill from the request size as 16 kHz 16-bit mono WAV (bytes/32000 s), min 10 s.
- **Tavily** `search`: $0.008 per 2xx reply; `search_depth: "advanced"` in the request = $0.016.
- Non-2xx replies: only a provider-reported cost is recorded; otherwise nothing.
- Prices are constants in `meter.rs` with their source and date.
- **Closed**: `opencode` and `groq chat/completions` (no reported cost; the phone config does not use them).

## R8. Gate and quota check
- **Decision**: `require_subscription` middleware after `require_caller` on every signed-in route except
  `/subscription` and `/quota`. Caches `sub → (active, expiry, fetched)` for 60 s. `FREE_SUBS` (comma-separated
  `sub`s) skip both gate and quota.
- Quota: before forwarding `/v1/*`, read the period's `usd`; `usd ≥ QUOTA_USD` → refuse. After the reply,
  `INSERT … ON CONFLICT DO UPDATE SET usd = usage.usd + $x` (atomic). In-flight calls may overshoot by one call.
- **Status code**: both refusals are `402` with `{"kode": "langganan"}` or `{"kode": "kuota", "reset": "YYYY-MM-DD"}`.
  Clients decide by `kode`, never by status alone: OpenRouter itself answers 402 when the server's credit runs out,
  and providers answer 429 for rate limits.

## R9. Clients
- `core::net::blocked(err: &str) -> Option<String>`: finds `"kode":"langganan"` / `"kode":"kuota"` (and `reset`) in an
  error string and returns the Indonesian line. `agent.rs` non-2xx errors keep the first 300 chars of the body, like
  `json_reply`. Phone hub, host and firmware speak/show that line instead of the generic failure.
- App: dio interceptor sees 402 `langganan` → `AppCubit` moves to `AppPhase.subscribe`. Subscribe page (Android):
  product from `in_app_purchase`, buy, restore; purchase stream → `POST /subscription` → `completePurchase`.
  Desktop: same page without purchase buttons, text "Berlangganan lewat app Sorarin di Android", button "Cek lagi".
- Settings: "Pemakaian" row, `LinearProgressIndicator(value: persen/100)` + "NN%", from `GET /quota`.
