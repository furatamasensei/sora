# Tasks: Custom Instructions

**Spec**: `specs/016-custom-instructions/spec.md` | **Plan**: `plan.md` | Completed on `feat/memory-instructions`.

## Phase 1 — Server

- [x] T001 Return `about`, `style` and the switch from `GET /prefs` (with `015-memory`), readable by a device token.
- [x] T002 Cover it in `storage_tests` (`prefs_reach_every_device_including_the_glasses`), including another account.

## Phase 2 — Core

- [x] T003 Add `about`/`style` to `memory::Context` and parse them from `/prefs`.
- [x] T004 Append both sections to `system_prompt`, only when signed in and non-empty.
- [x] T005 Prompt tests: both included; empty fields omitted; switch off keeps the instructions; own keys have none.

## Phase 3 — App

- [x] T006 `MemoryRepository` reads and writes the two fields through `/prefs` and `PUT /settings`.
- [x] T007 `InstructionsCubit` with a 600 ms debounce and a save on close.
- [x] T008 `InstructionsPage` with two 1500-character fields, counters, saved/saving state.
- [x] T009 Settings row + `/instructions` route.
- [x] T010 l10n keys in en/id/ja/pt; `flutter gen-l10n`.
- [x] T011 Widget test for the text, counter and save; `flutter analyze` on the touched files.

## Phase 4 — Verification (root agent)

- [ ] T012 Run the core, server and Flutter tests listed in `quickstart.md`.