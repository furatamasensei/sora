# Tasks: Memory

**Spec**: `specs/015-memory/spec.md` | **Plan**: `plan.md` | All tasks completed on `feat/memory-instructions`.

## Phase 1 — Server store

- [x] T001 Add the `memories` table to `server/migrations/001_init.sql`.
- [x] T002 Add `Memory` model + registration in `server/src/models/`.
- [x] T003 Route `memories` through `records::blob` / `set_blob`.
- [x] T004 Add `accounts::memory_ok` validation + unit tests.
- [x] T005 Add `GET/PUT /memories` handlers and the `mod`/route registration.
- [x] T006 Add `GET /prefs` (instructions + switch + facts) readable with a device token.
- [x] T007 Add storage tests: facts survive, sealed, per account, null deletes, validation, device token; `/prefs`
  defaults, merge, isolation, unauthorized.

## Phase 2 — Core

- [x] T008 `core/src/memory.rs`: `Fact`, `Context`, `spec()`, `context()`, `prompt_list()` with caps, `run()` with
  add/update/forget and secret refusal; unit tests.
- [x] T009 Offer `ingat` when signed in and dispatch it in `tools::run_with`.
- [x] T010 Read `context()` at the start of every turn, so an app edit applies to the next message.
- [x] T011 Inject the instructions and the facts into `system_prompt`, gated by the switch; prompt tests
  (included/omitted/caps/own keys/off).

## Phase 3 — App

- [x] T012 `MemoryRepository` over `/prefs` (prefetch, snapshot, save fact, forget all, save prefs, forget on sign-out).
- [x] T013 `MemoryCubit` (snapshot start, optimistic delete, rollback, delete all) + tests.
- [x] T014 `MemoryPage` (newest first, swipe/icon delete, Hapus semua with confirmation) + widget tests.
- [x] T015 Settings: "Sora boleh mengingat" switch and the memory row; wiring, prefetch at sign-in, route.
- [x] T016 l10n keys in en/id/ja/pt; `flutter gen-l10n`.
- [x] T017 `flutter analyze` on the touched files.

## Phase 4 — Verification (root agent)

- [ ] T018 Run the core and server tests listed in `quickstart.md`.
- [ ] T019 Run the Flutter memory tests and analyze.