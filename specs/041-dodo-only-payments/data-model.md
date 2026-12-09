# Data Model: Dodo-Only Payments

## Subscription (existing, unchanged shape)

- `source`: now `play` or `dodo` only. A leftover `xendit` row (testing only) is never written again and is
  not managed by "Kelola langganan"; the account follows the usual rules for its period (Free once it ends).

## Plan price (config)

- Each paid tier: one USD price (`DODO_PLAN_USD`, `TIER_MAX_USD`, `TIER_ULTRA_USD`) and one Dodo product id.
- Removed: IDR prices (`XENDIT_*_PLAN_IDR`) and `CREDIT_PACKS`.

## Removed

- `CreditOrder` model and its records functions. The `credit_orders` table stays in the database, unused.
