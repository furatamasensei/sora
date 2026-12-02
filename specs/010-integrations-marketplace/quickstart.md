# Quickstart: prove the Integrations marketplace works

Prerequisites: a test account on the sorarin server (server side merged by the market-server worker), the app built on
the phone, `app/.env` pointing at the server. No command in this list is run by the implementing agent; the
parent runs them at the PR gate.

## 1. Core (Rust)

```powershell
cargo test -p sora-core integrations
cargo test -p sora-core tools
cargo test -p sora-core agent
```

Expected: the tool list contains an integration tool only when its id is installed; `gmail_send` refuses without the
draft from `gmail_draft` and without `confirmed: true`; a 409 clears the installed list so the next turn refetches;
the prompt names uninstalled tools; a signed-out device calls no server.

## 2. App (Flutter)

```powershell
flutter test app/test/features/integrations/integrations_repository_test.dart
flutter test app/test/features/integrations/integrations_page_test.dart
flutter test app/test/features/integrations/integration_detail_page_test.dart
flutter test app/test/features/agenda/agenda_page_test.dart
```

Expected: the list shows the five tools with their states at 360×740 and 1280×800 (no overflow, 1.6 text scale), the
detail page shows can/never, the connected account and the actions; a computer shows "Pasang dari aplikasi HP" instead
of install; the agenda page no longer has the connect banner and offers the quiet Integrasi link.

## 3. End to end on the phone (manual)

1. Fresh account → drawer → Integrasi: five tools, all "Pasang". No other screen asks for Google Calendar.
2. Pasang Google Calendar → only the events permission is asked → "Terpasang".
3. Agenda has events → the sheet "Samakan agendamu dengan Google Calendar?" shows at least one event → "Samakan" →
   both sides hold the same events, the sheet reports sent/received.
4. Ask Sora "tambah meeting besok jam 9" → the event is in Google Calendar and in Agenda.
5. Install Gmail only, ask Sora to email yourself, confirm → the mail arrives from your address; ask Sora to read your
   inbox → it says it can only send mail.
6. Remove Sorarin's access in the Google account's security settings → Calendar shows "Perlu disambungkan ulang"; new
   events keep saving in Agenda. Sambungkan ulang → pending events reach Google.
7. Copot Calendar → confirmation → Google access withdrawn when it was the last tool, Agenda data kept.

## 4. Server contract spot-checks

```powershell
curl -H "Authorization: Bearer <token>" https://<server>/integrations
curl -H "Authorization: Bearer <token>" https://<server>/integrations/calendar/sync-offer
```

Expected: five tool objects; `local_only` counts agenda events never pushed. A call to an uninstalled tool's route
answers 409 `integration_not_installed`; a broken grant answers 409 `integration_needs_reconnect`.
