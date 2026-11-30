# Contract: `/finance` entries for debts

`PUT /finance` takes `{id: entry | null}`. The server merges the entries per id, and `null` deletes one. These
rules extend `server/src/settings.rs` `fin_ok`; the core and the app write exactly these shapes.

## Debt entry

```json
"d1764547200000": {
  "debt": true,
  "who": "Budi",
  "dir": "piutang",
  "amount": 500000,
  "at": "2026-12-01",
  "due": "2026-12-15",
  "note": "buat servis motor",
  "pays": [{"id": "p1764633600000", "amount": 200000, "at": "2026-12-02"}],
  "updated": 1764633600
}
```

Server rules:

- `who` is a string of 1–60 characters.
- `dir` is `piutang` or `hutang`.
- `amount` is an integer > 0.
- `at` is a string. `due` and `note` are optional strings, and `note` is ≤ 200 characters.
- `pays` is an array of `{id: string, amount: integer > 0, at: string}`, and the sum of their amounts is
  ≤ `amount`.
- `updated` is an optional integer.
- No other keys are allowed.

## Mirror transaction

An existing transaction shape plus one optional key:

```json
"d1764547200000_0": {"type": "out", "amount": 500000, "cat": "Pinjaman", "at": "2026-12-01",
                     "merchant": "Budi", "note": "Pinjaman ke Budi", "debt": "d1764547200000", "src": "sora"}
"d1764547200000_p1764633600000": {"type": "in", "amount": 200000, "cat": "Pinjaman", "at": "2026-12-02",
                     "merchant": "Budi", "note": "Bayar pinjaman Budi", "debt": "d1764547200000/p1764633600000"}
```

Server rule: `debt` is an optional string on a transaction.

## One change, one request

| Change | Entries in the PUT |
|---|---|
| add debt | the debt + `<id>_0` |
| pay | the debt (with the new payment) + `<id>_<payId>` |
| settle | as pay, with the amount left |
| edit amount or date | the debt + `<id>_0` |
| edit a payment | the debt + `<id>_<payId>` |
| delete debt | the debt, `<id>_0` and every `<id>_<payId>`, all `null` |
| delete a payment | the debt without it + `<id>_<payId>`: `null` |
