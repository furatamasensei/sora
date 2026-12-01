# Data Model: 008 Langganan + Kuota

## subscriptions (Postgres)
| Column | Type | Notes |
|---|---|---|
| `token` | text PK | Play purchase token |
| `sub` | text NOT NULL | account (Google `sub`); index |
| `product_id` | text NOT NULL | `sora_bulanan` |
| `state` | text NOT NULL | Play `subscriptionState` minus prefix (`active`, `in_grace_period`, `canceled`, `on_hold`, `paused`, `expired`, `pending`) or `revoked` |
| `expiry` | bigint NOT NULL | Unix seconds, `lineItems[0].expiryTime` |
| `updated_at` | bigint NOT NULL | Unix seconds |

Rules: a token belongs to one `sub` forever. An account is active when any of its rows is
`active`/`in_grace_period`/`canceled` with `expiry > now`. Its current period end = max `expiry` of those rows.

State transitions (from Google, via `POST /subscription` or RTDN refetch):
`pending → active → (canceled → expired) | (in_grace_period → active | on_hold → active | expired)`; any → `revoked` (voided purchase).

## usage (Postgres)
| Column | Type | Notes |
|---|---|---|
| `sub` | text | account |
| `period_end` | bigint | the subscription expiry this period ends at |
| `usd` | double precision NOT NULL DEFAULT 0 | summed real cost |
| PK | (`sub`, `period_end`) | |

Rules: written only by the proxy after a reply; `usd = usd + x` atomically. A new `period_end` starts at 0.
`persen = min(100, round(usd / QUOTA_USD × 100))`.

## Server state (memory)
- `subs_cache: sub → (active: bool, period_end: i64, fetched: Instant)`, 60 s; cleared by RTDN/`POST /subscription`.
- `play_token: (access_token, valid_until)`.
- Config: `PLAY_PACKAGE`, `PLAY_SERVICE_ACCOUNT` (JSON, base64), `RTDN_AUDIENCE`, `RTDN_PUSH_SA`, `QUOTA_USD`
  (default 4.82), `FREE_SUBS`.
