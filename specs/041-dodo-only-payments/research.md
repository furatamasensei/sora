# Research: Dodo-Only Payments

## Is there live Xendit data to migrate?

- **Decision**: no migration.
- **Rationale**: `az containerapp show -n sorarin-api` (2026-12-09) lists only `XENDIT_PLAN_IDR`,
  `XENDIT_MAX_PLAN_IDR`, `XENDIT_ULTRA_PLAN_IDR`; without `XENDIT_SECRET_KEY` and `XENDIT_WEBHOOK_TOKEN` the server
  reports Xendit unavailable, so no checkout, QRIS order or webhook could ever succeed in production.
- **Alternatives considered**: a data migration converting Xendit rows: nothing to convert.

## What to do with the `credit_orders` table

- **Decision**: stop creating and using it in code; leave existing tables untouched.
- **Rationale**: dropping a table is irreversible and buys nothing; credits were only negative usage
  (`credit_apply` = `usage_add(-usd)`), so no other code reads the table.
- **Alternatives considered**: `DROP TABLE credit_orders`: destructive, no benefit.

## Checkout request shape

- **Decision**: keep `POST /payments/checkout` with `provider`; accept only `dodo`, anything else 400
  `unknown_provider`. `jenis: kredit` is no longer recognised.
- **Rationale**: the current app already sends `provider: dodo`; older desktop builds keep working for Dodo.
- **Alternatives considered**: dropping the field: breaks older clients for no gain.

## Options response for older apps

- **Decision**: `/payments/options` omits `xendit` and `kredit`.
- **Rationale**: the app parses both as optional (`?? const {}`, missing list → none), so older builds simply see
  Xendit unavailable and no packs.
