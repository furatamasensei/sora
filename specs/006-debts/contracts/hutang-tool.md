# Contract: Sora's `hutang` tool

Offered only when signed in to Sora, like `keuangan`. It writes the entries in
[finance-entries.md](finance-entries.md).

## Description (for the model)

Debts between the user and other people: who owes whom, payments, what is left.

- `add` a loan: "Budi pinjam 500rb" = piutang (Budi owes the user); "aku pinjam 1 juta ke Sinta" = hutang.
- `pay`: a payment on a debt.
- `settle`: paid off.
- `list`: open debts with totals ("siapa aja yang masih utang ke aku?").
- `update`: change a due date, note, amount or name.
- `delete`: remove a debt the user says was a mistake.

Money in and out is recorded automatically; do not also call `keuangan`. Ask the user when the person, the
direction or the amount is unclear.

## Arguments

| Name | Type | Used by |
|---|---|---|
| `action` | enum `add, pay, settle, list, update, delete` | all |
| `who` | string | add (required); pay/settle/update/delete to find the debt; list to filter |
| `dir` | enum `piutang, hutang` | add (required); pay/settle/list to narrow |
| `amount` | integer (rupiah) | add (required), pay (required), update |
| `at` | `YYYY-MM-DD` | add/pay: the day (default today) |
| `due` | `YYYY-MM-DD` or `""` | add/update: the due date; `""` removes it |
| `note` | string | add/update |
| `id` | string | pay/settle/update/delete: a debt id from `list` when several match |

## Replies (JSON text)

- add: `{"added": {id, who, dir, amount, due?}}`
- pay: `{"paid": amount, "who", "left"}`. When `left` is 0 it also adds `"lunas": true`.
- settle: as pay, with the whole amount left, so the reply ends with `"lunas": true`
- list: `{"piutang_total", "hutang_total", "debts": [{id, who, dir, amount, left, due?, late?}]}` (open only)
- update and delete: `{"updated": ...}` / `{"deleted": ...}`
- Every change (add, pay, settle, update, delete) also carries `"sisa_semua": {piutang_total, hutang_total}` after
  it, so Sora quotes totals instead of adding them up.
- Several debts match:
  `{"pilih": [{id, who, dir, left}], "catatan": "Tanya pengguna yang mana; jangan catat dulu."}`
- Errors, written as plain notes for the model:
  - no open debt for the name;
  - a payment larger than what is left (it says how much is left);
  - a missing amount;
  - a date that is not `YYYY-MM-DD`.
