# Feature Specification: Hutang Piutang (debts and receivables)

**Feature Branch**: `006-debts`

**Created**: 2026-12-01

**Status**: Draft

**Input**: User description: "Hutang piutang (debts and receivables) in Keuangan. A record per person: who, direction (aku berhutang ke dia = hutang / dia berhutang ke aku = piutang), principal amount, date, optional due date, note. Partial payments (cicilan): each payment recorded with amount and date; the remaining balance falls until lunas. Every loan and every payment also becomes a cash transaction automatically (lending out = uang keluar, borrowing = uang masuk, a repayment received = masuk, a repayment made = keluar) under its own category so it never counts as spending or income in reports/budgets. Optional due date with a reminder on that day (phone notification / Sora). Recorded through Sora by chat or voice and manually in a new Hutang Piutang tab in the Keuangan page (add, record a payment, mark lunas, see totals owed to me / owed by me). Stored sealed on the server with the existing finance data."

Decisions taken with the owner before this spec (2026-12-01): payments may be partial; loans and payments
also appear as money in/out automatically; an optional due date comes with a reminder; recording works both
through Sora and by hand in the app.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Tell Sora about a loan and ask who still owes (Priority: P1)

The owner lends or borrows money and tells Sora in their own words, by typing or speaking: "catat Budi
pinjam 500rb", "aku pinjam 1 juta ke Sinta, bayar akhir bulan". Later they say "Budi udah bayar 200rb" or ask
"siapa aja yang masih utang ke aku?" and Sora answers with names and what is left.

**Why this priority**: this is how the owner already handles everything else with Sora; the record is useful
on its own even before there is a screen for it.

**Independent Test**: with an empty list, tell Sora about one loan, one payment and ask who still owes; the
answer names the person with the right remaining amount.

**Acceptance Scenarios**:

1. **Given** no debts, **When** the owner says "catat Budi pinjam 500rb", **Then** Sora records that Budi owes
   the owner Rp500.000 from today and confirms it in one sentence.
2. **Given** Budi owes Rp500.000, **When** the owner says "Budi udah bayar 200rb", **Then** a payment of
   Rp200.000 is recorded and Sora says Rp300.000 is left.
3. **Given** Budi owes Rp300.000 and the owner owes Sinta Rp1.000.000, **When** the owner asks "siapa aja yang
   masih utang ke aku?", **Then** Sora names Budi with Rp300.000 and does not list Sinta.
4. **Given** the owner says "aku pinjam 1 juta ke Sinta, bayar tanggal 30", **Then** a debt the owner owes Sinta
   is recorded with the 30th of this month (or the next 30th) as its due date.
5. **Given** two open debts with people named Budi, **When** the owner says "Budi bayar 100rb", **Then** Sora
   asks which one before recording anything.

---

### User Story 2 - Loans and payments show up as money in and out (Priority: P1)

Every time money changes hands for a loan, the owner's cash records reflect it: lending Rp500.000 is money out,
Budi paying back Rp200.000 is money in, borrowing from Sinta is money in, paying Sinta back is money out. These
movements never count as spending, income or against a budget.

**Why this priority**: without it the owner's balance and monthly report are wrong the moment they lend
money; it was an explicit decision.

**Independent Test**: record a loan and a payment, then open the month's records: both movements are there
under the loan category, and the month's spending, income and budgets are unchanged.

**Acceptance Scenarios**:

1. **Given** a new piutang of Rp500.000 to Budi, **Then** a money-out record of Rp500.000 for "Pinjaman ke
   Budi" appears on that date under the loans category.
2. **Given** Budi pays Rp200.000, **Then** a money-in record of Rp200.000 appears under the loans category.
3. **Given** these records, **When** the owner looks at the month's spending, income or a budget, **Then** none
   of them is counted there.
4. **Given** a payment is removed, **Then** its money-in/out record is removed with it.

---

### User Story 3 - The Hutang Piutang tab (Priority: P2)

In Keuangan, a new tab lists every open debt: two totals at the top ("Orang lain berhutang ke kamu" and "Kamu
berhutang"), then each person with what is left, the due date and how far it has been paid. The owner can add
one, record a payment, mark it lunas, edit or delete it, and see settled ones separately.

**Why this priority**: the owner also records by hand and needs one place to see the whole picture; Sora
already covers the essentials.

**Independent Test**: add a piutang by hand, record a partial payment, mark it lunas; the totals and the
settled section change each step.

**Acceptance Scenarios**:

1. **Given** the tab, **When** the owner adds "Budi, dia berhutang, Rp500.000, jatuh tempo 15 Des", **Then** it
   appears with Rp500.000 left and the due date, and the "owed to you" total rises by Rp500.000.
2. **Given** that debt, **When** the owner records a payment of Rp200.000, **Then** it shows Rp300.000 left and
   the payment in its history.
3. **Given** that debt, **When** the owner marks it lunas, **Then** a final payment for the remaining Rp300.000
   is recorded and it moves to the settled section.
4. **Given** a payment larger than what is left, **Then** the app refuses it and says how much is left.
5. **Given** a debt past its due date and not settled, **Then** it is marked as late.

---

### User Story 4 - Reminder on the due date (Priority: P3)

When a debt with a due date is not settled by that day, the owner's phone shows a reminder that morning
("Hari ini jatuh tempo: Budi, sisa Rp300.000"), and Sora mentions it when asked what is due.

**Why this priority**: useful, but the list already shows due and late debts.

**Independent Test**: create a debt due today with money left; the phone shows the reminder; settle it before
the day and no reminder appears.

**Acceptance Scenarios**:

1. **Given** a debt due today with money left, **Then** one reminder appears on the phone that day.
2. **Given** a debt settled before its due date, **Then** no reminder appears.
3. **Given** a due date changed or removed, **Then** the reminder follows the new date or is cancelled.

### Edge Cases

- A name said differently later ("budi", "Budi Santoso"): matched to the existing open debt when only one fits;
  otherwise Sora asks.
- Several loans to the same person: each is its own record with its own remaining amount; Sora's answer and
  the tab can show the person's total.
- A payment with no open debt for that person: Sora says there is none and records nothing.
- A loan with no amount said ("Budi pinjam duit"): Sora asks how much.
- Amounts in words ("setengah juta", "1,5jt"): understood like the existing money records.
- Deleting a debt: its payments and their money in/out records go with it, after a confirmation in the app.
- A due date in the past when added: accepted and shown as late.
- Offline or the server unreachable: nothing is half-saved; the owner is told plainly to try again.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The system MUST keep debts: a person's name, a direction (the owner owes them = hutang, they owe
  the owner = piutang), the amount lent, the date, an optional due date and an optional note.
- **FR-002**: The system MUST keep payments against a debt (amount, date) and show the remaining amount as the
  amount lent minus all payments; a debt with nothing left is settled (lunas).
- **FR-003**: The system MUST refuse a payment larger than the remaining amount, and amounts of zero or less.
- **FR-004**: Recording a debt MUST also record its money movement (piutang: money out; hutang: money in), and
  each payment MUST record the opposite movement, all under a dedicated loans category on the same date.
- **FR-005**: Money movements in the loans category MUST NOT count as spending, income or against any budget
  in the finance summaries, insights or Sora's money answers.
- **FR-006**: Editing a debt's amount or date, or a payment's amount or date, MUST update its money movement;
  deleting a debt or payment MUST delete its movements.
- **FR-007**: Sora MUST be able to add a debt, record a payment, settle a debt, list open debts (by direction or
  person, with totals) and change or remove a due date, by chat or voice.
- **FR-008**: Sora MUST ask instead of guessing when the person, direction or amount is unclear, or when more
  than one open debt matches.
- **FR-009**: The Keuangan page MUST have a Hutang Piutang tab with the two totals, open debts (remaining
  amount, due date, progress, late mark), settled debts apart, and actions to add, pay, settle, edit and delete.
- **FR-010**: A debt with a due date and money left MUST raise one phone reminder on that day; settling,
  changing or removing the due date MUST update or cancel it.
- **FR-011**: Debts and payments MUST be stored per account, sealed on the server like the existing finance
  data, and be the same on every device the owner signs in to.
- **FR-012**: Everything the owner reads or hears about debts MUST be plain Indonesian with rupiah amounts
  written the usual way (Rp300.000).

### Key Entities

- **Debt**: one loan between the owner and a person: name, direction (hutang/piutang), amount lent, date, due
  date (optional), note (optional), settled or not.
- **Payment**: money paid back on one debt: amount, date; belongs to exactly one debt.
- **Loan money record**: the money-in or money-out record that mirrors a debt or a payment in the existing
  finance records, in the loans category, linked to it.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A loan or payment told to Sora in one sentence is recorded correctly (person, direction, amount)
  in at least 9 of 10 phrasings from a test list of 10 everyday sentences.
- **SC-002**: After any sequence of loans, payments, edits and deletions, the remaining amounts and the two
  totals equal the amounts lent minus payments, with no rounding differences.
- **SC-003**: The month's spending, income and budget progress are identical before and after recording loans
  and payments.
- **SC-004**: The owner can add a debt by hand in under 20 seconds and record a payment in under 10 seconds.
- **SC-005**: A debt due today with money left produces exactly one reminder that day; a settled one produces
  none.

## Assumptions

- One owner per account; the other person is just a name, not a contact or another Sora user (no shared
  debts, no messages to them).
- Rupiah only, whole rupiah amounts, like the existing finance records; no interest.
- The reminder fires on the due date in the morning, phone time; desktop shows debts but does not notify.
- The loans category is a new fixed category (e.g. "Pinjaman") the owner cannot use for normal spending.
- Existing finance records, budgets and insights stay as they are; only their totals skip the loans category.
