# Tasks: Sora as the phone's default assistant (overlay)

**Input**: `specs/002-default-assistant/` (plan, spec, research, data-model, contracts/assist-channel.md, quickstart)
**Tests**: included for new logic (mic gate, page text, bridge mapping).

## Phase 1: Setup

- [x] T001 Re-read AGENTS.md build rules before any phone build (cargokit patch, arm64 only)

## Phase 2: Foundational

- [x] T002 [P] Write failing tests in core/src/page.rs: HTML → text drops script/style/nav, collapses whitespace,
  caps at 12,000 chars, keeps the title; non-http(s) URLs refused (contracts/assist-channel.md `baca_halaman`)
- [x] T003 Implement core/src/page.rs and register tool `baca_halaman` in core/src/tools.rs (spec + run), `mod page`
  in core/src/lib.rs
- [x] T004 Add `PhoneCommand::Assist { on }` and binary `AssistScreen { text, url }` in
  app/native/hub/src/signals/mod.rs; run `rinf gen` for the Dart bindings
- [x] T005 Write a failing test in app/native/hub/src/actors/barge.rs for the mic gate: `ear_on(front, ear, enroll,
  assist)` = (front || assist) && (ear || assist || enroll)
- [x] T006 Implement `ear_on` in barge.rs and use it in app/native/hub/src/actors/phone/mod.rs with a new `ASSIST`
  atomic; on Assist{on:true} set listen Awake at once; on false clear the session screen

## Phase 3: User Story 2 - Become the default assistant (P1)

- [x] T007 [P] [US2] Add app/android/app/src/main/res/xml/assist_service.xml and the services in AndroidManifest.xml
  (SoraAssistService with BIND_VOICE_INTERACTION, SoraSessionService, SoraRecognitionService stub)
- [x] T008 [P] [US2] Kotlin: SoraAssistService.kt, SoraSessionService.kt, SoraRecognitionService.kt (stub) in
  app/android/app/src/main/kotlin/com/yui/yui_companion/
- [x] T009 [US2] MainActivity.kt: `yui/assist` channel methods `isAssistant` (RoleManager.isRoleHeld) and
  `openAssistantSettings` (ACTION_VOICE_INPUT_SETTINGS, fallback ACTION_MANAGE_DEFAULT_APPS_SETTINGS)
- [x] T010 [US2] Settings row "Jadikan Sora asisten default" with its state in app/lib/features/settings/view/
  settings_page.dart (and the same row in onboarding), using the house list tile style

## Phase 4: User Story 1 - Ask about what is on screen (P1) 🎯 MVP

- [x] T011 [US1] SoraSession.kt: show with screenshot + assist; JPEG (≤1280 px, q80) from onHandleScreenshot;
  AssistStructure text (≤4,000 chars) and AssistContent.webUri from onHandleAssist (data-model.md AssistSession.jpeg,
  AssistSession.text, AssistSession.url); bottom card view (ring, status, heard, reply, close); `start`/`stop` over
  `yui/assist` on MainActivity's engine; no engine → startAssistantActivity(MainActivity)
- [x] T012 [US1] app/lib/features/assistant/engine/assist_bridge.dart: handle `start`/`stop` → PhoneCommandAssist +
  AssistScreen; while open relay PhoneView → `view` (data-model.md CardView.state, CardView.heard, CardView.reply,
  CardView.note); `close` when the conversation ends; wire it in phone_engine.dart
- [x] T013 [P] [US1] Test assist_bridge mapping (PhoneView → CardView) in
  app/test/features/assistant/assist_bridge_test.dart
- [x] T014 [US1] PhoneHost (app/native/hub/src/actors/phone/host.rs): camera source "layar" while a session jpeg
  exists, `photo_from("layar")` returns it, sysinfo adds the screen text and link; protected screen → sysinfo says
  the screen can't be seen

## Phase 5: User Story 3 - Act on what is on screen (P2)

- [x] T015 [US3] Prompt line in core/src/agent.rs: with screen context, "catat ini / antar ke sini / masukin kalender"
  use the existing tools with what the screen shows; update the prompt test

## Phase 6: User Story 4 - Read the page behind the screen (P3)

- [x] T016 [US4] Tool description of `baca_halaman` points to the screen's link when present (core/src/tools.rs)

## Phase 7: Polish

- [x] T017 Run affected tests: `cargo test -p yui-core --lib`, `cargo test -p hub`, new Flutter tests
- [x] T018 Rebuild the app (Kotlin + Rust changed) over USB and run quickstart steps 1–7; record results — done on the phone except US4 ("ringkas artikel ini" via baca_halaman), not run yet
- [x] T019 Mark tasks done; commit on `002-default-assistant`

## Dependencies

Setup → Foundational (T002–T006) → US2 (selectable) → US1 (overlay, needs US2 to test) → US3 → US4 → Polish.

## Parallel examples

T002 (core) with T007/T008 (Android files); T013 with T014.

## Implementation strategy

MVP = Foundational + US2 + US1 ("ini apa?" over any app). US3/US4 are prompt/tool polish on top.
