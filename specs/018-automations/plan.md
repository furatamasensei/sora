# Implementation Plan: Automations

**Branch**: `018-automations` (Sora worktree) + `feat/automations` (Sorarin worktree)
**Spec**: [spec.md](./spec.md) · **Research**: [research.md](./research.md) · **Data**: [data-model.md](./data-model.md)

## Summary

An `automations` table (+ its run inbox), CRUD routes, a 30-second tick that claims due slots atomically and
dispatches a job, and a server-side agent turn (six read/add tools, quota-metered OpenRouter call, 2-minute limit)
that writes a conversation and an inbox row. The app adds an Automations page, a create/edit sheet, and a repository
that also exposes the run inbox for the parallel notifications page.

## Technical Context

- Rust server: Laravel for Rust 0.1.4, Postgres, database queue. No new crate.
- Flutter app: existing ApiClient (disk cache + auth), cubit-per-page, `showAdaptiveSheet`, `DrawerTile`,
  `context.l10n` in four languages.
- Server code: `server/src/actions/automations.rs` (schedule math, claim, run), `server/src/jobs/run_automation.rs`,
  `server/src/http/handlers/automations.rs`, `server/src/models/automation.rs` + `automation_run.rs`,
  `server/migrations/002_automations.sql`.
- App code: `app/lib/features/automations/{data,bloc,view}`.

## Constitution Check

- Evidence: schedule math and the run are unit/integration tested (mock OpenRouter).
- Smallest complete change: reuse `accounts`, `play::access`, `meter`, the sessions document and the existing
  draw pattern; no new dependency, no new model of time.
- Privacy: everything stays the account's own sealed stores; the prompt and summary travel to OpenRouter only, like
  every other Sora call; no email or personal data added to requests.
- One codebase: the server owns the schedule; the app only renders and edits it.
- Plain Indonesian: every user-facing line in the app, and the run's skip/failure lines, are plain words.

## Project Structure (touched)

```text
server/
  migrations/002_automations.sql
  database/migrations/2026_01_01_000003_create_automations.rs
  src/actions/automations.rs           schedule math, claim, tools, the turn
  src/http/handlers/automations.rs     index/store/update/destroy/run/runs
  src/jobs/run_automation.rs           the queued run (2-minute limit)
  src/models/{automation,automation_run}.rs
  src/{app,routes/mod,actions/mod,jobs/mod,models/mod}.rs   wiring
  tests/automations_tests.rs           scheduling, limit, run, quota skip, sessions
app/
  lib/features/automations/data/automations_repository.dart
  lib/features/automations/bloc/automations_cubit.dart
  lib/features/automations/view/automations_page.dart
  lib/features/automations/view/widgets/automation_editor_sheet.dart
  lib/app/{router,services,app_cubit}.dart, home drawer, l10n ×4
  test/features/automations/{automations_repository_test,automations_page_test}.dart
```

## Risks

- The model may answer without calling a tool: the summary is still a valid run (`ok`), just less informed.
- A fixed UTC offset is wrong across a DST change; Sora's users' zones have none.
- A job killed by a deploy between the claim and the write loses that slot; the next slot is unaffected.
