---
description: "Ordered implementation tasks for feature 007-agenda"
---

# Tasks: Agenda & 2-Way Google Calendar Sync

**Input**: Design documents in `specs/007-agenda/` (`spec.md`, `plan.md`, `data-model.md`, `contracts/agenda-api.md`) and `docs/superpowers/specs/2026-12-01-agenda-design.md`.  
**Constraint**: Zero new dependencies in any `Cargo.toml` or `app/pubspec.yaml`. Do NOT run full test suites from subagents; run only affected tests.

## Phase 1: Server Storage & Schema Foundation

- [ ] T001 Add `agenda` table (`sub text PRIMARY KEY, blob bytea NOT NULL, updated_at bigint NOT NULL`) in `server/migrations/001_init.sql` and register `"agenda" => Ok("agenda")` in `server/src/db.rs::Db::blob_table` (update `every_sealed_kind_has_a_table` test in `server/src/db.rs`).
- [ ] T002 [P] Extend `item_ok` in `server/src/settings.rs` to permit optional `"gcal_id"` (string) and `"gcal_hash"` (string) on tasks and 1-level subtasks; add unit tests in `server/src/settings.rs`. Make `load` and `merge` (or `open`/`seal` helpers) accessible to `server/src/agenda.rs`.
- [ ] T003 [P] Refactor `server/src/calendar.rs` to expose `pub(crate)` helpers (`is_connected`, `access_token`, `google_call` or `calendar_api` request helper) without changing `/calendar/connect`, `/calendar/status`, or `/calendar/forward` behavior.

## Phase 2: Server Agenda Endpoints & 2-Way Google Calendar Sync

- [ ] T004 Create `server/src/agenda.rs` with `AgendaEvent` / `SyncMeta` validation (`agenda_ok`, forbidding `_sync` in `PUT /agenda`), canonical `gcal_hash` computation, timezone offset parsing (`X-Timezone-Offset`, default `25200`), `GET /agenda` (0 Google calls, strips `_sync`), and `PUT /agenda` (1 MB limit, merges `{id: event | null}`, records deleted `gcal_id`s, triggers auto-sync if connected).
- [ ] T005 Implement 2-way incremental sync engine (`sync_account` and `POST /agenda/sync`) in `server/src/agenda.rs`: push pending `deleted_gcal_ids`, create/update Agenda events, create/update/delete dated To-dos across `/notes` (`YYYY-MM-DDTHH:MM` -> 1h timed + popup 0m; `YYYY-MM-DD` -> all-day `date`..next day), pull Google events via `syncToken` (initial full sync + `nextPageToken` pagination + `410 Gone` reset & full retry), and reconcile remote edits/cancellations back into `agenda` and `notes`.
- [ ] T006 Hook `notes_put` in `server/src/settings.rs` to diff pre/post `/notes` for removed `gcal_id`s, honor `X-Timezone-Offset` and `X-Skip-Calendar-Sync: 1` headers, push dated To-do changes to Google Calendar when connected (non-fatal on Google failure), and return the updated `/notes` JSON.
- [ ] T007 Register `mod agenda;` and routes `/agenda` (`GET`, `PUT`, 1 MB body limit) and `/agenda/sync` (`POST`) under `signed_in` in `server/src/main.rs`.
- [ ] T008 Add comprehensive unit/integration tests in `server/src/agenda.rs` (using mock HTTP server like `server/src/main.rs` tests) covering: `GET /agenda` offline/unconnected (0 Google calls), `PUT /agenda` validation & `_sync` rejection, `POST /agenda/sync` 2-way push/pull, `410 Gone` syncToken reset, `PUT /notes` dated task/subtask sync + `X-Skip-Calendar-Sync: 1`, and `409` when unconnected.

## Phase 3: Rust Core (`core/`) & Hub Event Signals

- [ ] T009 [P] Update `core/src/lists.rs`: add optional `gcal_id: String` and `gcal_hash: String` on `Item` (preserving plain-string serialization when empty); update `NotesSync` to accept `skip_calendar_sync: bool` (`X-Skip-Calendar-Sync: 1`), `tz_offset: Option<i32>` (`X-Timezone-Offset`), and update local `daftar` cache from the `PUT /notes` response body so `gcal_id`/`gcal_hash` stay fresh locally.
- [ ] T010 [P] Refactor `core/src/calendar.rs` so `calendar_url` points to `/agenda`: implement local KV caching (`"agenda"` + `"agenda_pending"` offline queue, flushing pending before reads), `list` merging `/agenda` events + dated `/notes` items within `[from, to]`, and `add`/`remind`/`update`/`delete` writing to `PUT /agenda` (with `X-Timezone-Offset`).
- [ ] T011 Update `core/src/tools.rs` to remove `remind_due` (superseded by server `PUT /notes` sync hook) and pass `remind` (false when tainted) to `lists::run_args` so tainted turns send `X-Skip-Calendar-Sync: 1`.
- [ ] T012 Update `core/src/agent.rs` `system_prompt`: add a clear routing bullet for `kalender` (events/meetings/appointments with date/time vs `daftar` tasks vs `pasang_alarm`) and remove stale "phone-only" mention of `kalender` in `agent.rs`, `app/native/hub/src/actors/phone/host.rs`, and `firmware/src/engine.rs`.
- [ ] T013 [P] Emit `ChatEvent` `changed` signals for `"agenda"` (on `kalender`) and `"todo"` / `"agenda"` (on `daftar`) in `app/native/hub/src/actors/phone/host.rs` and `app/native/hub/src/actors/desktop.rs` (via `host/src/assistant.rs` if needed) so Flutter updates automatically after Sora tool calls.
- [ ] T014 Update and expand Rust `core` unit tests in `core/src/calendar.rs`, `core/src/lists.rs`, `core/src/tools.rs`, and `core/src/agent.rs` (unified `list`, offline `agenda_pending` queue, `X-Skip-Calendar-Sync: 1` on tainted `daftar`, `gcal_id`/`gcal_hash` round-trip, `tool_specs`).

## Phase 4: Flutter Data Layer & Todo Integration

- [ ] T015 [P] Update `app/lib/features/todo/data/todo_item.dart` (`TodoItem`) to parse, preserve, and serialize optional `gcalId` (`gcal_id`) and `gcalHash` (`gcal_hash`), keeping plain-string serialization when all optional fields are empty.
- [ ] T016 Update `app/lib/features/todo/data/todo_repository.dart` to send `X-Timezone-Offset` on `PUT /notes`, update `_memory` from the server's `PUT /notes` response map (capturing `gcal_id`/`gcal_hash`), and add `followSora` stream subscription for `"todo"`.
- [ ] T017 Update `app/lib/features/todo/bloc/todo_list_cubit.dart` to remove client-side `_calendar.remind(...)` calls and `needCalendar` snackbar warnings (dated To-dos now work in Agenda without Google Calendar and sync automatically on server when connected).
- [ ] T018 [P] Create `app/lib/features/agenda/data/agenda_event.dart` (`AgendaEvent` & `AgendaDisplayItem` models) and `app/lib/features/agenda/data/agenda_repository.dart` (`snapshot`, `cached`, `fetch`, `prefetch`, `saveAll`/`upsert`/`delete`, `sync`, `forget`, `followSora`, `X-Timezone-Offset` header, Dio disk cache).
- [ ] T019 Update `app/lib/features/calendar/data/calendar_repository.dart` (or coordinate via `AgendaRepository`) so connecting Google Calendar (`connect()`) triggers initial `POST /agenda/sync`, and wire `AgendaRepository` into `app/lib/app/services.dart`, `app/lib/app/app.dart`, and `app/lib/app/app_cubit.dart` (`prefetch`, `signOut`).

## Phase 5: Flutter Agenda UI (`/agenda`)

- [ ] T020 Create `app/lib/features/agenda/bloc/agenda_cubit.dart` managing `AgendaState` (events, dated To-dos merged from `TodoRepository`, selected date, focused month/week, `isWeekly` toggle, `syncing` flag, `calendarConnected`, optimistic event CRUD, To-do checkbox toggling, and plain Indonesian error messages).
- [ ] T021 [P] Build `app/lib/features/agenda/view/widgets/calendar_grid.dart`: custom monthly calendar grid (Sen–Min) with event/To-do indicator dots, today/selected highlights, month/year navigation, "Hari ini" jump, and weekly 7-day strip toggle (zero new packages).
- [ ] T022 [P] Build `app/lib/features/agenda/view/widgets/agenda_day_list.dart` and `app/lib/features/agenda/view/widgets/agenda_sheet.dart`: chronological daily list unifying Agenda events and dated To-dos (interactive To-do checkboxes, list/tag badges, tap To-do to open `/todo/task`, tap event to edit) + add/edit/delete bottom sheet with confirmation dialog.
- [ ] T023 Build `app/lib/features/agenda/view/agenda_page.dart` using `Readable`, `RefreshIndicator`, `ListView.builder` (per `app/CLAUDE.md`), AppBar manual Sync button, Google Calendar connect banner/chip (Android connect action; desktop phone-connect info), and FAB to add an Agenda event.
- [ ] T024 Register `/agenda` route in `app/lib/app/router.dart` and add `(TablerIcons.calendarEvent, 'Agenda', '/agenda')` to `HomeDrawer._pages` in `app/lib/features/home/view/widgets/home_drawer.dart`.

## Phase 6: Verification & Polish

- [ ] T025 [P] Add Flutter unit & widget tests in `app/test/features/agenda/` (model round-trip, `AgendaCubit` optimistic CRUD / To-do toggle / sync states, `CalendarGrid` / `AgendaPage` rendering) and update `app/test/features/todo/` for `gcal_id`/`gcal_hash`.
- [ ] T026 Run scoped test suites:
  - `cargo test -p sorarin-server agenda` & `cargo test -p sorarin-server settings` & `cargo test -p sorarin-server db`
  - `cargo test -p sora-core --lib`
  - `flutter test test/features/agenda test/features/todo`
  - `flutter analyze` (scoped / project lint check)
- [ ] T027 Verify zero new dependencies in `Cargo.toml` / `Cargo.lock` / `app/pubspec.yaml` and run phone verification (built-in Agenda offline/unconnected, Sora voice/chat `"besok jam 5 pagi ada meeting"`, `/agenda` UI month/week/checkbox/sheet, and 2-way Google Calendar sync).
