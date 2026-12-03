# Quickstart: validating 012

Prerequisites: sorarin server on this branch running locally (`server/.env` with Google client), Sheets enabled in Google Cloud project `sora-516305` (today only Calendar is enabled), the `spreadsheets` scope added to the consent screen's data access, the tester listed as a test user. App on this branch: phone (`flutter run -d <phone>`, cargokit patch checked) or desktop (`flutter run -d windows --dart-define-from-file=.env`).

## Automated (affected tests only, at the PR gate)
- Core: `cargo test -p sora-core --lib agent::` and `--lib integrations::` (plan gate, expiry, single consume, voice words, activity codes).
- Server (sorarin): `cargo test -p server --test integrations_tests` (open by link, grid, batch, cell, scope → reconnect, 403/404 → file_unreachable).
- App: `flutter test test/features/chat/plan_card_test.dart test/features/chat/file_card_test.dart test/features/viewer/` plus `test/features/integrations/`.

## Manual (US1–US4)
1. Integrasi → Sheets shows "Perlu disambungkan ulang" for an old install; reconnect grants spreadsheets.
2. Paste a spreadsheet link: "baca file ini": the reply line shows Menghubungkan → Membaca <name>; no plan card.
3. "buat tab Desember 2026 dari template November 2026, isi 2 baris …": plan card with numbered steps; the file is unchanged in Google Sheets.
4. Batal: unchanged, card shows Dibatalkan. Repeat, Konfirmasi: the line shows Mengerjakan → Menyelesaikan; the tab exists with November's formulas; summary + file card; the panel opens (right side on desktop, new page on phone) on Desember 2026.
5. Edit a cell in the panel: it shows in Google Sheets on another device within 5 s.
6. Double-tap Konfirmasi on a fresh plan: one tab created.
7. Reopen the conversation: cards keep their state; the file card reopens the panel.
8. "kirim email ke …": plan card with recipient/subject; nothing sent before Konfirmasi.
