# Implementation Plan: Hutang Piutang (debts and receivables)

**Branch**: `006-debts` | **Date**: 2026-12-01 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/006-debts/spec.md`

## Summary

Debts live in the account's existing `/finance` map on the server, beside the transactions, budgets and rules:
one entry per debt with its payments inside. Each loan and each payment writes its mirror transaction in the
same request, so nothing is ever half-saved. The mirrors use a fixed category, "Pinjaman", that every summary
skips. Sora gets a `hutang` tool in the Rust core, built on the finance module's request helper. The app gets a
third Keuangan tab with add/pay/settle/edit/delete sheets. On the phone, the app schedules one local
notification per open debt with a due date, re-synced whenever the finance data loads.

## Technical Context

**Language/Version**: Rust 2021 (core, server), Dart 3 / Flutter (app), Kotlin only via plugin

**Primary Dependencies**:
- Existing: serde_json (core/server), flutter_bloc, the app's `ApiClient`.
- New: `flutter_local_notifications` for the due-date reminder (see research R4).

**Storage**: the existing sealed `/finance` blob per account (server, AES-256-GCM); new entry shapes only, no
new table.

**Testing**:
- `cargo test -p sora-core --lib debts`
- `cargo test -p sorarin-server settings`
- `flutter test test/features/finance`

**Target Platform**:
- Android phone: everything, including the reminder.
- Desktop: everything except the reminder.
- Glasses: the Sora tool works there through the shared core.

**Project Type**: mobile/desktop app + Rust core + server

**Performance Goals**: the Hutang Piutang tab opens from cached data like the other tabs (no extra request).

**Constraints**:
- One PUT per change (the debt + its mirror transactions together).
- Whole rupiah amounts.
- No money is ever counted twice in summaries.

**Scale/Scope**: tens of debts per account; payments per debt in the tens.

## Constitution Check

| Principle | Check |
|---|---|
| I. Evidence | Each step is verified by tests; the phone check (Sora phrasing list for SC-001, the reminder) is run before "done". |
| II. Smallest change | Reuses `/finance`, `finance::call`, `norm_day`, the finance cubit and its sheets' style. One new dependency (notifications); research R4 shows why there is nothing to reuse. |
| III. Privacy | Debts sealed with the finance blob; no new data leaves the device beyond it. |
| IV. One codebase | The tool lives in `core` (phone, desktop, glasses). The server validation and the app parse the same shapes ([contracts/finance-entries.md](contracts/finance-entries.md)). |
| V. Plain Indonesian | All app text and Sora's tool notes are Indonesian. Amounts are written as Rp300.000. |

No violations.

## Project Structure

### Documentation (this feature)

```text
specs/006-debts/
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/
│   ├── finance-entries.md   # the /finance entry shapes (debt, mirror txn)
│   └── hutang-tool.md       # Sora's tool: actions, arguments, replies
└── tasks.md                 # /speckit-tasks
```

### Source Code

```text
server/src/settings.rs                      # fin_ok: the debt shape, a txn's `debt` link
core/src/debts.rs                           # new: the `hutang` tool (add, pay, settle, list, update, delete)
core/src/finance.rs                         # "Pinjaman" category; summary skips it
core/src/tools.rs, core/src/lib.rs          # register the tool (signed in only, like keuangan)
app/lib/features/finance/data/debt.dart     # new: Debt, Payment; FinData gains debts
app/lib/features/finance/data/txn.dart      # FinData parses debts; Txn keeps `debt`
app/lib/features/finance/data/fin_stats.dart        # statistics skip "Pinjaman"
app/lib/features/finance/data/debt_reminders.dart   # new: sync local notifications from the open debts
app/lib/features/finance/bloc/finance_cubit.dart    # add/pay/settle/edit/delete debt (one saveAll each)
app/lib/features/finance/view/finance_page.dart     # third tab
app/lib/features/finance/view/widgets/debts_tab.dart  # new: totals, open/settled lists
app/lib/features/finance/view/widgets/debt_sheet.dart # new: add/edit debt, record a payment
app/android/app/build.gradle.kts            # core library desugaring (required by the notifications plugin)
```

**Structure Decision**: the existing app/core/server split. The debt is a finance entry, so every layer that
already speaks `/finance` grows one shape instead of a new endpoint.

## Complexity Tracking

None.
