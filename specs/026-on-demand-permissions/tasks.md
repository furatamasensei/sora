# Tasks: Short Onboarding, Permissions When Needed

**Input**: Design documents from `/specs/026-on-demand-permissions/`
**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/permission-gate.md, quickstart.md
**Tests**: one small test per new piece of logic (constitution II).

## Phase 1: Setup

- [X] T001 Add the new texts to all four ARB files (permission page title/body for N keys, "Not now", "Open settings" reuse, tool refusal snackbar, voice offer title/body/"Record my voice"/"Later", reminder-without-notifications snackbar) in app/lib/l10n/app_{id,en,ja,pt}.arb, then `flutter gen-l10n`

## Phase 2: Foundational (blocks every story)

- [X] T002 Extract the onboarding's frame (VoiceGlow, VoiceRing with `shape`, sliding title/body/actions page) into `OnboardingFrame` in app/lib/features/onboarding/view/onboarding_frame.dart, and make `_permClip` public there (`permissionClip`); onboarding_page.dart builds on it with no visual change
- [X] T003 Create `PermissionPage(keys)` on `OnboardingFrame` in app/lib/features/onboarding/view/permission_page.dart: orb/clip of the first key, title naming every key (`capabilityLabel`), body from `capabilityWhy`, Allow → `engine.grant` each key, all granted → pop(true), Not now → pop(false), permanently denied → "Open settings" + re-check on resume (contracts/permission-gate.md step 4)
- [X] T004 Add the `/permission?keys=` route returning the page's bool in app/lib/app/router.dart (not in the redirect set)
- [X] T005 Add `Future<bool> ensure(List<String> keys)` (base: true) and make `ensureMic()` call it in app/lib/features/assistant/engine/engine.dart
- [X] T006 Implement `PhoneEngine.ensure` per contracts/permission-gate.md (refresh, drop granted per data-model.md `Permission need.keys`, not resumed → false, push route through a navigator hook set by the app, queue with `oneAtATime`) in app/lib/features/assistant/engine/phone_engine.dart
- [X] T007 [P] Test `PhoneEngine.ensure` decisions (all granted → true with no page; not resumed → false; page result passed through) in app/test/features/assistant/permission_gate_test.dart

**Checkpoint**: the gate works on its own.

## Phase 3: User Story 1 - Start in two screens (P1) 🎯 MVP

**Independent test**: new user → welcome → done → chat; typed message answered with nothing granted.

- [X] T008 [US1] `onboardingSteps` returns welcome, done (data-model.md `Onboarding steps`); drop the info, permission, assistant and voice branches and `permissionsOnly` in app/lib/features/onboarding/view/onboarding_page.dart
- [X] T009 [US1] Remove "login with missing permissions → onboarding", `permissionsOnly` and the launch `askPermissions` page in app/lib/app/app_cubit.dart (and its use in app/lib/features/home/view/home_page.dart / home_shell.dart)
- [X] T010 [P] [US1] Update the steps test and the onboarding widget tests in app/test/features/onboarding/onboarding_page_test.dart and app cubit tests in app/test/app/app_cubit_test.dart

## Phase 4: User Story 2 - Asked when the action needs it (P1)

**Independent test**: each gated action shows its page, then the dialog, and continues after Allow.

- [X] T011 [US2] Add `List<String> get permissions` to `PhoneTool` in app/lib/features/assistant/phone_tools/phone_tool.dart and set it per research.md R3 in app/lib/features/assistant/phone_tools/tools/{call_tool,message_tools,location_tool,navigation_tool,music_tools}.dart (overlay only when the app is not in front)
- [X] T012 [US2] `PhoneTools.run` asks the gate before `tool.run`; refused → throw the plain reason (contracts/permission-gate.md, Tool side) in app/lib/features/assistant/phone_tools/phone_tools.dart; wire the engine's `ensure` in app/lib/app/services_io.dart (or where PhoneTools.all is built)
- [X] T013 [US2] Raise the tool result wait from 25 s to 90 s in app/native/hub/src/actors/phone/host.rs
- [X] T014 [US2] Voice mode asks through `ensureMic` (already) → now via the page; settings' voice recording likewise in app/lib/features/chat/view/chat_view.dart and app/lib/features/settings/view/settings_page.dart
- [X] T015 [US2] Ask `Notifikasi app` when a reminder is saved (research.md R7) in app/lib/features/agenda/view/widgets/event_sheet.dart, app/lib/features/todo/view/todo_task_page.dart and app/lib/features/finance/view/widgets/debt_sheet.dart
- [X] T016 [P] [US2] Test `PhoneTools.run` with a refusing gate (throws the reason, tool not run) and a granting gate in app/test/features/assistant/phone_tools_test.dart

## Phase 5: User Story 3 - Refusal says why (P2)

**Independent test**: refuse mic and phone access; reasons visible, typed chat still works.

- [X] T017 [US3] Snackbar for a refused mic (exists) and refused reminder notifications; verify the tool reason reaches the reply (no code if the model path already carries it) in app/lib/features/chat/view/chat_view.dart
- [X] T018 [US3] Permanently denied path tested in app/test/features/onboarding/permission_page_test.dart

## Phase 6: User Story 4 - Voice offer at first voice use (P2)

**Independent test**: first voice mode → offer once; Later → never again; Settings can record.

- [X] T019 [US4] After `ensureMic` in `_startVoice`: `view.voice < 0` and data-model.md `Voice offer state.voice_offered` unset → show the offer on `OnboardingFrame`; Record → `startEnroll()`, Later → continue; both set `voice_offered` in app/lib/features/chat/view/chat_view.dart
- [X] T020 [P] [US4] Test: offer shown once, not with a voiceprint, in app/test/features/chat/chat_view_test.dart

## Phase 7: User Story 5 - Assistant from Settings (P3)

- [X] T021 [US5] Confirm the Settings default-assistant row (app/lib/features/settings/view/settings_page.dart) shows the onboarding's explanation text; remove the onboarding's assistant step leftovers (strings stay for Settings)

## Phase 8: Polish

- [ ] T022 `flutter analyze` on touched files; remove unused l10n keys only if no screen uses them
- [ ] T023 Run quickstart.md on the phone; affected tests only (`flutter test` per file above); one `cargo check -p hub` for host.rs

## Dependencies

- Phase 2 blocks all stories. US1 needs only T002 (frame) for the shorter onboarding.
- US2 needs T003–T006. US3 builds on US2. US4 needs T005 and T002. US5 independent.

## Parallel examples

- T007, T010, T016, T020 (tests in different files) once their code exists.
- T011 tool files in parallel with T015 reminder sheets.

## Implementation strategy

MVP = Phase 2 + US1 + US2 (onboarding short and every permission still reachable when used). Then US3, US4, US5.
