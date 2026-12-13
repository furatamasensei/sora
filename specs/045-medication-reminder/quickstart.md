# Quickstart: Medication Reminder

Prereqs: sorarin server running locally (or staging) with this branch; app on the phone via one `flutter run -d <phone>`.

1. Server tests: `cargo test -p server meds` → validator, duration, take/which-one, status pass.
2. App tests: `flutter test test/features/meds` → day mark, reminder plan, page pass.
3. Sora: say "tambahin obat" → Sora asks name, dose, times, reminder times, duration one by one; Obat page and Agenda show the doses (spec US1).
4. Say "udah minum obat" with one medicine → marked with time; with two → Sora asks which (US2).
5. Ask "udah minum obat belum?" → answer names medicine + time or what is open (US3).
6. Obat page: strip shows green check for completed days, red for missed past days (US4).
7. Let a dose time pass untaken → notification, repeat after 15 min; "Tunda 15 menit" silences for 15 min; turn reminders off → none (US5).
8. Turn on "Kirim ke Google Calendar" → one recurring event per slot appears; turn off → removed.
