# Tasks: Sora on the web

Legend: `[S]` = Sorarin worktree (`C:/Users/donny/dev/wt/sorarin-web`), everything else is the Sora worktree.

## Phase 1 — the server's shared turn

- [x] T001 [S] `server/src/services/agent.rs`: the turn, both prompts, the tools, the readers, the metering.
- [x] T002 [S] `server/src/actions/automations.rs`: use the module; `Turn::scheduled` keeps the old limits.
- [x] T003 [S] `server/src/http/handlers/chat.rs`: `POST /chat`, SSE through `Streamed::channel`.
- [x] T004 [S] `server/src/http/handlers/mod.rs`, `server/src/routes/mod.rs`: register under the subscription group.
- [x] T005 [S] `server/ERROR_CODES.md`: `invalid_chat`.
- [x] T006 [S] `server/tests/web_chat_tests.rs`: the events, the refusal, the lock, the validation.
  Run: `cargo test -p sorarin-server --test web_chat_tests` and `cargo test -p sorarin-server --test automations_tests`
  and `cargo test -p sorarin-server --lib services::agent::`

## Phase 2 — the compile boundary

- [x] T007 `app/lib/core/platform*.dart`, `core/prefs*.dart`: the platform's own bits behind one import.
- [x] T008 `app/lib/features/assistant/engine/sora_view_native.dart`: the bindings' views → `SoraView` (the shared
  view no longer imports rinf).
- [x] T009 `app/lib/features/chat/data/chat_event.dart`, `chat_transport*.dart`, `chat_sse.dart`: one event, one
  transport, the frame parser.
- [x] T010 `app/lib/features/auth/data/google_auth_{platform,io,web}.dart`; `core/network/pinning_platform*.dart`;
  `features/notes/data/note_images*.dart`.
- [x] T011 every `Platform.isAndroid` in the shared UI → `isAndroid` (the sweep; 15 files).

## Phase 3 — the browser build

- [x] T012 `app/lib/features/assistant/engine/web_engine.dart`: no voice, no devices.
- [x] T013 `app/lib/app/services.dart` + `services_platform*.dart`: one wiring, the platform's parts injected.
- [x] T014 `app/lib/main_web.dart`, `app/web/{index.html,manifest.json,_headers,_redirects}`.
- [x] T015 `app/tools/deploy_web.ps1`, `docs/web-app.md`.
- [x] T016 chat page: no voice mode, no paperclip in a tab; onboarding without the voice step.

## Phase 4 — tests

- [x] T017 `app/test/features/chat/chat_sse_test.dart`: frames, comments, a broken frame.
- [x] T018 `app/test/features/chat/chat_transport_web_test.dart`: a reply's events, a refusal's code, a new session.

## Commands for the gate

```powershell
# app
cd C:/Users/donny/dev/wt/sora-web/app
flutter pub get
flutter gen-l10n
flutter analyze lib test
flutter test test/features/chat/chat_sse_test.dart test/features/chat/chat_transport_web_test.dart `
  test/features/chat/chat_cubit_test.dart test/features/chat/chat_view_test.dart `
  test/features/notes/note_images_test.dart test/app/locale_cubit_test.dart test/app/theme_cubit_test.dart `
  test/app/localization_test.dart test/l10n/l10n_check_test.dart
flutter build web --release -t lib/main_web.dart -o build/web

# server
cd C:/Users/donny/dev/wt/sorarin-web
cargo test -p sorarin-server --test web_chat_tests
cargo test -p sorarin-server --test automations_tests
cargo test -p sorarin-server --lib services::agent::
```