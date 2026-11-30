# Quickstart: validating Hutang Piutang

## Prerequisites

- Server running locally with this branch (`server/.env`).
- Phone with `flutter run` attached, built with `SORARIN_SERVER=http://127.0.0.1:8080` and `adb reverse tcp:8080`.
- Signed in.

## 1. Unit tests (affected only)

```
cargo test -p sora-core --lib debts
cargo test -p sorarin-server settings
flutter test test/features/finance
```

Expected:

- Tool actions behave as in [contracts/hutang-tool.md](contracts/hutang-tool.md).
- The server accepts or refuses the shapes in [contracts/finance-entries.md](contracts/finance-entries.md).
- Statistics are unchanged by "Pinjaman" records.

## 2. Through Sora (US1, US2, SC-001)

In the chat, one at a time:

1. "catat Budi pinjam 500rb" → recorded as piutang Rp500.000. The Transaksi tab shows a money-out record of
   Rp500.000 under Pinjaman.
2. "Budi udah bayar 200rb" → "sisa Rp300.000". A money-in record of Rp200.000 is added under Pinjaman.
3. "aku pinjam 1 juta ke Sinta, bayar tanggal 30" → hutang Rp1.000.000, due on the 30th.
4. "siapa aja yang masih utang ke aku?" → Budi Rp300.000 only.
5. Ringkasan tab: spending, income and budget progress are the same as before step 1 (SC-003).

Then run the 10 everyday phrasings (SC-001) and count the correct ones; at least 9 must be right.

## 3. By hand (US3)

Keuangan → Hutang Piutang:

1. Add "Rina, dia berhutang, Rp150.000, jatuh tempo hari ini". The "owed to you" total rises by Rp150.000.
2. Record a payment of Rp200.000 → refused, with "sisa Rp150.000".
3. Record Rp50.000 → Rp100.000 left. Mark it lunas → it moves to Lunas.
4. Delete Sinta's debt → its records are gone from Transaksi.

## 4. Reminder (US4, SC-005)

1. Add a debt due today with money left, then put the app in the background. One notification
   "Hari ini jatuh tempo: … sisa …" appears (for testing, a debt due today is scheduled one minute ahead
   instead of 08:00 once past).
2. Settle it the day before its due date → no notification on that day.
