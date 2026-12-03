# Tasks: Automations

Legend: [S] Sorarin worktree (`C:/Users/donny/dev/wt/sorarin-automations`), [A] Sora worktree
(`C:/Users/donny/dev/wt/sora-automations`). No task runs a build or a test (the root agent does, once, at the PR).

## Phase 1 — Server data and schedule math [S]

- [x] T001 `server/migrations/002_automations.sql`: `automations` and `automation_runs` (data-model.md).
- [x] T002 `server/database/migrations/2026_01_01_000003_create_automations.rs` includes it.
- [x] T003 `server/src/models/automation.rs`, `automation_run.rs`, exported from `models/mod.rs`.
- [x] T004 `next_run` + civil-date helpers with unit tests (daily, weekly, monthly, month-end clamp, offsets).

## Phase 2 — CRUD and inbox [S]

- [x] T005 `records`: list/insert/update/delete/clamp-by-account, claim-next-run, put-run, runs list.
- [x] T006 `handlers/automations.rs`: index, store, update, destroy, run, runs (validation, 404, 409, 202).
- [x] T007 Routes under the subscription group; handler module exported.
- [x] T008 `tests/automations_tests.rs`: create/list/update/delete, delete keeps inbox, limit, validation,
      runs limit.

## Phase 3 — The scheduled turn [S]

- [x] T009 `actions/automations.rs`: tools (six), system prompt, quota/metered turn, session + inbox writes.
- [x] T010 `jobs/run_automation.rs`: 2-minute limit, one try.
- [x] T011 Tick `automations` every 30 s in `app.rs` (server host only) → `automations::tick`.
- [x] T012 Tests: a due run writes the session, charges usage, advances the slot, second tick does nothing; quota
      skip; lapsed subscription skip; run-now queues.

## Phase 4 — App [A]

- [x] T013 `automations_repository.dart`: models, snapshot, load, prefetch, create/update/delete/runNow, runs().
- [x] T014 `automations_cubit.dart`: starts from the snapshot, toggle, delete, run now.
- [x] T015 `automations_page.dart` + `automation_editor_sheet.dart`: list, switch, next/last, sheet, delete
      confirmation, run now.
- [x] T016 Route `/automations`, drawer row under Integrasi, service wiring, prefetch at sign-in.
- [x] T017 l10n keys in `app_{en,id,ja,pt}.arb`; `flutter gen-l10n`.
- [x] T018 Tests: repository (parse, prefetch, create body), page (rows from cache, switch, delete, editor save).

## Phase 5 — Verify (root agent only)

- [x] T019 `flutter analyze` on touched files; `flutter gen-l10n`.
- [ ] T020 `cargo test -p sorarin-server --test automations_tests` and `--lib actions::automations`.
- [ ] T021 `flutter test test/features/automations/`.
