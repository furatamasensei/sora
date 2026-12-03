# Data Model: External Payments

## subscriptions (extended)

| Column | Type | Rule |
| --- | --- | --- |
| token | text PK | Play purchase token, Xendit plan id, or Dodo subscription id |
| sub | text NOT NULL | account |
| product_id | text NOT NULL | `sora_bulanan` or the provider product/plan |
| state | text NOT NULL | active / in_grace_period / canceled / on_hold / expired / revoked |
| expiry | bigint NOT NULL | Unix seconds; period end |
| updated_at | bigint NOT NULL | Unix seconds |
| **source** | text NOT NULL DEFAULT 'play' | play / xendit / dodo |

Existing rows become `play`; no Play code changes its value.

## payment_links

| Column | Type | Rule |
| --- | --- | --- |
| ref | text PK | random 32 hex chars; what the provider echoes |
| sub | text NOT NULL | account, never sent to the provider |
| provider | text NOT NULL | xendit / dodo |
| created_at | bigint NOT NULL | Unix seconds |

One row per checkout; kept for webhook resolution (small; no pruning needed at this scale).

## credit_orders

| Column | Type | Rule |
| --- | --- | --- |
| id | text PK | random 32 hex chars, also Xendit `reference_id` |
| sub | text NOT NULL | owner |
| provider | text NOT NULL | xendit |
| provider_id | text NOT NULL DEFAULT '' | Xendit QR id |
| idr | bigint NOT NULL | pack price |
| usd | double precision NOT NULL | credit added when paid |
| status | text NOT NULL | menunggu / lunas / kedaluwarsa |
| qr | text NOT NULL DEFAULT '' | QRIS payload |
| expires | bigint NOT NULL | Unix seconds |
| created_at | bigint NOT NULL | Unix seconds |
| paid_at | bigint | Unix seconds, null until paid |

A paid order subtracts `usd` from `usage.usd` for the current period exactly once (status transition
guarded by `WHERE status = 'menunggu'`).

## payment_events

| Column | Type | Rule |
| --- | --- | --- |
| id | text PK | provider event id (Dodo `webhook-id`, Xendit callback `id` or provider id + event) |
| provider | text NOT NULL | xendit / dodo |
| at | bigint NOT NULL | Unix seconds |

Insert with `ON CONFLICT DO NOTHING`; insertion that changes 0 rows means "already processed".
