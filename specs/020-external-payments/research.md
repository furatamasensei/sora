# Research: External Payments

## Provider choice per region

- **Decision**: Xendit (IDR) for `id` locale, Dodo Payments (USD) elsewhere, both auto-renewing.
  Android remains Google Play only (Play policy forbids steering digital subscriptions elsewhere).
- **Why**: Xendit covers Indonesian cards and e-wallets with IDR settlement; Dodo is a merchant of
  record for global cards.
- **Evidence**: Xendit docs (payment sessions, subscription webhooks, QR codes); Dodo docs (checkout
  sessions, subscriptions, Standard Webhooks).

## Checkout, no account id at providers

- **Decision**: create an opaque `payment_links` row per checkout, send its ref as Xendit
  `reference_id` / Dodo `metadata.ref`; the webhook resolves the account server-side. Do not send
  the account id or email.
- **Why**: the project forbids personal data at outside services; Dodo's hosted page collects the
  buyer's email itself.

## Subscription state mapping

| Provider event | Stored state | Period end |
| --- | --- | --- |
| Xendit `recurring.plan.activated`, `recurring.cycle.succeeded` | `active` | plan/cycle next cycle timestamp, else current end / now+31d |
| Xendit `recurring.cycle.retrying` | `in_grace_period` | unchanged |
| Xendit `recurring.cycle.failed` | `on_hold` | unchanged |
| Xendit `recurring.plan.inactivated` | `canceled` | unchanged (access until then) |
| Dodo `subscription.active`, `renewed` | `active` | `current_period_end` / `next_billing_date` |
| Dodo `subscription.cancelled` | `canceled` | `next_billing_date` / existing |
| Dodo `subscription.on_hold`, `failed`, `paused` | `on_hold` | existing |
| Dodo `subscription.expired` | `expired` | event time |

The existing `is_active` rule (active, in grace, or canceled before expiry) is reused unchanged.

## Credits

- **Decision**: Xendit dynamic QR (`POST /qr_codes`) per pack; a paid `qr.payment` (or polled status)
  subtracts the pack's USD from `usage.usd` for the current period, which raises the remaining budget.
- **Why**: quota is computed as used/budget; subtracting used is additive, needs no schema change, and
  resets naturally when the period end changes.
- **Defaults**: Rp25.000→$1.50, Rp50.000→$3.00, Rp100.000→$6.00 (config; placeholders around
  Rp16.500/USD, adjustable without an app release).

## Webhook security

- Xendit: constant-time compare of `x-callback-token` with `XENDIT_WEBHOOK_TOKEN`.
- Dodo: Standard Webhooks, `v1,<base64 HMAC-SHA256>` over `id.timestamp.body`; secret after
  `whsec_` is base64; reject timestamps more than 300 s from now; accept any matching signature.
- Idempotency: insert the provider event id into `payment_events` first; a duplicate returns 200.

## Prices

The Play Console price is not in the repo. Tests show `Rp165.000`; `specs/008` says "~$10, IDR local
price". Defaults: `XENDIT_PLAN_IDR=165000`, `DODO_PLAN_USD=10`; both env-configurable.

## Alternatives rejected

- **Xendit invoice links**: one-time, not auto-renewing.
- **Storing card tokens ourselves**: card data and PCI scope; hosted checkout avoids it.
- **Making credits a second subscription**: the requirement is a one-time top-up.
