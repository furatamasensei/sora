---
description: "Tasks for Hutang Piutang"
---

# Tasks: Hutang Piutang (debts and receivables)

**Input**: design documents in `specs/006-debts/`. Entry shapes are in
[contracts/finance-entries.md](contracts/finance-entries.md); Sora's tool is in
[contracts/hutang-tool.md](contracts/hutang-tool.md).

**Tests**: included. The constitution (II) requires one small test for new non-trivial logic, and there is
money arithmetic here.

## Phase 1: Setup

- [X] T001 Add `flutter_local_notifications` to `app/pubspec.yaml` (check that `pubspec.lock` changes only the
  new packages). Enable core library desugaring in `app/android/app/build.gradle.kts`, which the plugin
  requires.

## Phase 2: Foundational (blocks every story)

- [X] T002 Server: accept the Debt entry and the transaction `debt` link in `fin_ok`, `server/src/settings.rs`:
  - Rules come from data-model.md `Debt.who`, `Debt.dir`, `Debt.amount`, `Debt.at`, `Debt.due`, `Debt.note`,
    `Debt.pays`, `Debt.updated`, `Payment.id`, `Payment.amount`, `Payment.at`.
  - The sum of the payments must not exceed `Debt.amount`.
  - A transaction may carry the optional `debt` string (data-model.md Loan money record).
  - Tests in the same file cover: valid, over-paid, wrong `dir`, extra key, a txn with `debt`.
- [X] T003 [P] Core: add the `"Pinjaman"` category in `core/src/finance.rs`, accepted for both `in` and `out`
  mirror records. Make the `summary` action skip it (income, spending, by category, budgets). Extend the
  finance tests: a Pinjaman txn leaves the summary unchanged.
- [X] T004 [P] App model: add `Debt` and `Payment` in `app/lib/features/finance/data/debt.dart`:
  - parse and serialize exactly the contract shape;
  - `paid`, `left`, `settled`, `late(today)` as in data-model.md Debt derived values.

  In `app/lib/features/finance/data/txn.dart`, `FinData` parses `debt: true` entries into `debts`, and `Txn`
  keeps its `debt` link.
- [X] T005 [P] App stats: `FinStats` in `app/lib/features/finance/data/fin_stats.dart` leaves
  `cat == 'Pinjaman'` out of every total, by-category, budget and insight. The transaction list still shows
  them. Test in `app/test/features/finance/fin_stats_test.dart`.

## Phase 3: User Story 1 - Tell Sora about a loan and ask who still owes (P1) 🎯 MVP

**Goal**: add, pay, settle, list, update and delete debts through Sora.
**Independent test**: quickstart §2 steps 1–4.

- [X] T006 [US1] Core tool in `core/src/debts.rs`:
  - The `spec()` and `run()` follow contracts/hutang-tool.md: actions add/pay/settle/list/update/delete,
    person matching as in research R3, and the `pilih` reply when several debts match.
  - Each change is one PUT through `finance::call` holding the debt and its mirror records (data-model.md Loan
    money record ids, `type` by direction).
  - Refused: a payment over `Debt.left`; an `amount` ≤ 0; a date that is not `YYYY-MM-DD` (reuse `norm_day`).
- [X] T007 [US1] Register `hutang` in `core/src/tools.rs` (only when signed in, beside `keuangan`; update the
  `tool_specs` test) and `pub mod debts` in `core/src/lib.rs`. Add one line to `rich_ui::PROMPT` or the agent
  prompt only if needed to stop the model from also calling `keuangan` for loans; check this on the phone first.
- [X] T008 [US1] Tests in `core/src/debts.rs`, using a fake `/finance` like `finance.rs`'s `Fin`:
  - add piutang → debt + `_0` out-record;
  - pay 200k → `left` 300k + in-record;
  - over-payment refused, nothing written;
  - settle → `left` 0;
  - list totals per direction;
  - two "Budi" → `pilih`;
  - delete removes the mirrors;
  - hutang directions mirror the other way.

## Phase 4: User Story 2 - Loans and payments show up as money in and out (P1)

**Goal**: the mirrors appear and nothing double counts.
**Independent test**: quickstart §2 step 5; SC-003.

- [X] T009 [US2] Verify on the phone after T006: the Transaksi tab lists the Pinjaman records with the person
  as merchant, and the Ringkasan totals and budgets are unchanged (T003, T005). Fix the category's label and
  icon in `app/lib/features/finance/data/categories.dart` so "Pinjaman" shows like the others.

## Phase 5: User Story 3 - The Hutang Piutang tab (P2)

**Goal**: see, add, pay, settle, edit and delete by hand.
**Independent test**: quickstart §3.

- [X] T010 [US3] Cubit actions in `app/lib/features/finance/bloc/finance_cubit.dart`: `addDebt`, `payDebt`,
  `settleDebt`, `editDebt`, `deleteDebt`, `deletePayment`.
  - Each builds the same entries as the core (contracts/finance-entries.md "One change, one request") in one
    `saveAll`.
  - A payment over `Debt.left` is refused with "Sisa RpX".
- [X] T011 [P] [US3] Tab view in `app/lib/features/finance/view/widgets/debts_tab.dart`:
  - two total cards (owed to you / you owe);
  - open debts, then late ones marked, then a "Lunas" section;
  - each row shows the name, what is left of the amount, a progress bar and the due date.
  - Use the finance page's existing widgets and spacing; the list is lazy (`ListView.builder`).
- [X] T012 [P] [US3] Sheets in `app/lib/features/finance/view/widgets/debt_sheet.dart`:
  - add/edit a debt: name, direction toggle, amount, date, due date, note;
  - record a payment (prefilled with the amount left), "Tandai lunas", delete with a confirmation.
  - Follow `txn_sheet.dart`'s look.
- [X] T013 [US3] Third tab "Hutang Piutang" in `app/lib/features/finance/view/finance_page.dart`, with the add
  button opening the debt sheet on that tab.
- [X] T014 [US3] Tests in `app/test/features/finance/debt_test.dart`:
  - remaining amounts after pays/edits/deletes (SC-002);
  - the cubit's PUT for each action matches the contract table;
  - over-payment refused.

## Phase 6: User Story 4 - Reminder on the due date (P3)

**Goal**: one notification on the due date for an open debt.
**Independent test**: quickstart §4.

- [X] T015 [US4] `app/lib/features/finance/data/debt_reminders.dart`: `sync(debts, today)` cancels the debt
  reminders and schedules one per open debt with `due ≥ today`, at 08:00 local time (research R4: inexact, the
  id from the debt id). The text is "Hari ini jatuh tempo: <who>, sisa Rp<left>". Android only; a no-op elsewhere.
- [X] T016 [US4] Call `sync` after every finance load and every debt change in `finance_cubit.dart` and at the
  sign-in prefetch (`finance_repository.dart`). Initialize the plugin once at app start in the app's services.
- [X] T017 [US4] Test the schedule choice (which debts, which instant, cancellations) with the plugin behind a
  small seam, in `app/test/features/finance/debt_reminders_test.dart`.

## Phase 7: Polish

- [X] T018 Rebuild the app (a new plugin) with the cargokit patch checked, and restart the server. Run
  quickstart §2–§4 on the phone, including the 10-phrasing SC-001 count. Record the results in this file.
- [X] T019 [P] Run the affected tests:
  - `cargo test -p sora-core --lib`
  - `cargo test -p sorarin-server`
  - `flutter test test/features/finance test/features/chat`

## Dependencies

- Setup (T001) blocks only US4.
- Foundational T002–T005 block all stories.
- US1 (T006–T008) comes before US2 (T009), which checks US1's records.
- US3 (T010–T014) needs only the foundation and can run alongside US1.
- US4 (T015–T017) needs T001 and T004.

## Parallel examples

- T003, T004 and T005 are separate files: run together after T002.
- US1 (core) and US3 (app) run side by side.
- T011 and T012 run side by side.

## Implementation strategy

1. MVP = Phase 1–3: Sora records and answers about debts, with mirrors written.
2. Add US2 (verification + category look).
3. Add US3 (the tab).
4. Add US4 (reminders).

Each step is checked on the phone before the next.

## Status (2026-12-01)

- Done and tested: all tasks (core 157, server 43, app finance + chat 66, desktop host compiles).
- T018 on the phone (2311DRK48G):
  - Sora: the four quickstart §2 sentences were recorded right.
  - SC-001: the 10-phrasing list scored 10/10 (add both ways, pay, settle, list, total, delete,
    "setengah juta", "minggu depan" → a due date). Sora called only `hutang`, never `keuangan`, so T007 needs
    no extra prompt line.
  - The tab: the totals, the late mark and the payment history show; a payment over what is left is refused
    with "Sisa Rp300.000"; a payment of Rp100.000 recorded.
  - Reminders: a debt Sora recorded is scheduled without opening Keuangan (alarms at 08:00 on its day). A
    notification on the `debts` channel showed "Hari ini jatuh tempo: Dodi" / "Dodi masih berhutang
    Rp75.000 ke kamu."
- Found and fixed on the phone:
  - The totals tile overflowed and the period chips showed on the debts tab.
  - Sora-recorded debts got their reminder only once Keuangan was opened; now the hub signals the app.
  - After a deletion Sora said the remaining total wrong (Rp225.000 for Rp425.000); each tool reply now
    carries `sisa_semua` with the totals.
