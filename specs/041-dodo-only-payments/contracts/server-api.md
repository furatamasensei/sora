# Server API changes (sorarin)

| Endpoint | Before | After |
|----------|--------|-------|
| `GET /payments/options` | `{ dodo, xendit, kredit, ... }` | `{ dodo, ... }`: `xendit` and `kredit` removed |
| `POST /payments/checkout` | `provider: xendit\|dodo`, or `jenis: kredit` + `idr` | `provider: dodo` only; other providers → 400 `unknown_provider` |
| `GET /payments/credits/{id}` | QRIS order status | removed (404) |
| `POST /payments/xendit/webhook` | Xendit callback | removed (404) |
| `POST /payments/cancel` | Xendit or Dodo | Dodo only; no Dodo row → existing "nothing to manage" error |
| `POST /payments/dodo/webhook` | unchanged | unchanged |

Settings removed: `XENDIT_SECRET_KEY`, `XENDIT_WEBHOOK_TOKEN`, `XENDIT_API`, `XENDIT_PLAN_IDR`,
`XENDIT_MAX_PLAN_IDR`, `XENDIT_ULTRA_PLAN_IDR`, `CREDIT_PACKS`.
