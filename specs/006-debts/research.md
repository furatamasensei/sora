# Research: Hutang Piutang

## R1. Where debts are stored

- **Decision**: entries in the existing `/finance` map: `{"debt": true, ...}` with the payments as an array
  inside the debt.
- **Rationale**:
  - `/finance` is already sealed per account, cached in the app and merged per id by the server.
  - Keeping the payments inside the debt makes "remaining = amount − payments" a read of one entry.
  - The server can check that the payments never exceed the amount in one place.
- **Alternatives considered**:
  - A new `/debts` endpoint and table: a second sealed blob, cache and fetch for the same screen.
  - Payments as separate entries: the remaining amount would need a scan, and over-payment could not be
    checked per entry.

## R2. Money in/out without double counting

- **Decision**: every loan and payment writes a normal transaction with `cat: "Pinjaman"` and a `debt` link.
  The ids are derived from the debt so they can be found without searching:
  - `<debtId>_0` for the loan;
  - `<debtId>_<payId>` for each payment.

  Summaries and statistics skip the category "Pinjaman": core `summary`, the app's `FinStats` totals,
  by-category, budgets and insights. The transaction list still shows the mirrors.
- **Rationale**: the owner's records stay complete, and spending, income and budgets keep their meaning
  (SC-003). Derived ids let edits and deletes reach the mirrors in the same PUT.
- **Alternatives considered**:
  - Excluding by the `debt` field rather than the category: older app versions would count the mirrors as
    "Lainnya".
  - The existing "Cicilan & Utang" spending category: it means installments to lenders and is real spending.

## R3. Matching a person by name (Sora)

- **Decision**: case-insensitive match on the open debts. Narrowed by the direction when it is given. An exact
  name wins; otherwise a name that contains the words said.
  - One match: use it.
  - Several: the tool returns them and a note to ask the owner which one.
  - None (for a payment): the tool says so, and nothing is written.
- **Rationale**: FR-008 says ask rather than guess. The model words the question; the tool only decides
  whether one record fits.

## R4. The due-date reminder

- **Decision**: `flutter_local_notifications`. On the phone, whenever the finance data loads or a debt changes,
  the app cancels its debt reminders and schedules one per open debt with a due date that has not passed, at
  08:00 local time on that day. The id is a hash of the debt id.
  - Scheduling is inexact (`inexactAllowWhileIdle`), so no exact-alarm permission is needed.
  - The time is converted to an absolute instant with `timezone`, which comes with the plugin.
- **Rationale**:
  - The app has POST_NOTIFICATIONS but nothing that schedules a notification for later.
    `flutter_foreground_task` only shows the running-service notification; `notification_listener_service`
    reads other apps' notifications.
  - The plugin keeps scheduled notifications across reboots with its own boot receiver.
  - Re-syncing from the data covers debts added by Sora on another device once the app loads finance.
- **Known limit**: a debt Sora records by voice on the phone gets its reminder the next time the app loads the
  finance data, which happens at sign-in prefetch and when the Keuangan page opens. Acceptable for a due date
  that is usually days away.
- **Alternatives considered**: a hand-written AlarmManager receiver in Kotlin, with its own boot handling and
  notification channel, would be more native code to keep than the standard plugin.

## R5. Sora's tool

- **Decision**: a separate tool `hutang`, rather than more actions on `keuangan`:
  - Actions: `add`, `pay`, `settle`, `list`, `update`, `delete`.
  - Offered only when signed in, like `keuangan`.
- **Rationale**: `keuangan`'s description and enum are already long. A separate tool keeps each description
  short, and lets the model pick by intent ("Budi pinjam" vs "makan bakso").
