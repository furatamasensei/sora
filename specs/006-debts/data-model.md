# Data Model: Hutang Piutang

All entries live in the account's `/finance` map (id → entry). Shapes on the wire:
[contracts/finance-entries.md](contracts/finance-entries.md).

## Debt

| Field | Type | Rule |
|---|---|---|
| `debt` | `true` | marks the entry |
| `who` | string | 1–60 characters, trimmed |
| `dir` | `"piutang"` \| `"hutang"` | piutang = they owe the owner; hutang = the owner owes them |
| `amount` | integer | > 0, whole rupiah |
| `at` | `YYYY-MM-DD` | the day the money changed hands |
| `due` | `YYYY-MM-DD`, optional | may be in the past (shown as late) |
| `note` | string, optional | ≤ 200 characters |
| `pays` | array of Payment | sum of `amount` ≤ Debt.amount |
| `updated` | integer, optional | Unix seconds of the last change |

- Id: `d<unix_ms>`, with `_<n>` appended if taken.
- Derived values:
  - `paid` = sum of `pays[].amount`;
  - `left` = `amount − paid`;
  - `settled` = `left == 0`;
  - `late` = not settled and `due` < today.

**States**: open (`left > 0`) → settled (`left == 0`). A payment's edit or deletion can reopen a settled debt.

## Payment (inside a Debt)

| Field | Type | Rule |
|---|---|---|
| `id` | string | `p<unix_ms>`, unique within its debt |
| `amount` | integer | > 0 and ≤ the debt's `left` before it |
| `at` | `YYYY-MM-DD` | the day it was paid |

## Loan money record (mirror transaction)

A normal finance transaction with:

- `cat: "Pinjaman"`;
- `debt: "<debtId>"` for the loan, or `"<debtId>/<payId>"` for a payment;
- id `<debtId>_0` for the loan, `<debtId>_<payId>` for a payment;
- `merchant`: the person's name;
- `note`: "Pinjaman ke Budi" / "Pinjaman dari Sinta" / "Bayar pinjaman Budi";
- `at`: the debt's or payment's day.

| Event | piutang | hutang |
|---|---|---|
| loan | `type: out` | `type: in` |
| payment | `type: in` | `type: out` |

- `amount` equals the debt's or payment's.
- The mirror is written, changed and deleted in the same PUT as its debt.
- Every summary, statistic, budget and insight skips `cat == "Pinjaman"`; the transaction list shows it.
