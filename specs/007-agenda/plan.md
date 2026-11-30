# Implementation Plan: Agenda & 2-Way Google Calendar Sync

**Branch**: `007-agenda` | **Date**: 2026-12-01 | **Spec**: [spec.md](spec.md)  
**Design Doc**: [2026-12-01-agenda-design.md](../../docs/superpowers/specs/2026-12-01-agenda-design.md)

## Summary

Add a built-in, AES-256-GCM encrypted Agenda stored in a new `agenda` Postgres table (`GET /agenda`, `PUT /agenda`, `POST /agenda/sync`) so reading the schedule makes zero Google Calendar API calls and works offline or without Google Calendar. Extend `TodoItem` with optional `gcal_id`/`gcal_hash` across server, Rust core, and Flutter so all dated To-dos (tasks and 1-level subtasks across `/notes`) appear in Agenda and auto-sync 2-way with Google Calendar via incremental `syncToken` (with `410 Gone` fallback and `X-Skip-Calendar-Sync: 1` taint guard). Add a new `/agenda` screen in Flutter (`HomeDrawer`) featuring a monthly grid, weekly view toggle, unified daily list with interactive To-do checkboxes, event add/edit/delete bottom sheet, and manual/connect sync controls—all in plain Bahasa Indonesia with zero new dependencies.

## Technical Context

**Language/Version**: Rust 2021 (`server`, `core`, `host`, `app/native/hub`), Dart 3 / Flutter (`app`)  
**Primary Dependencies**: Existing workspace crates & Flutter packages only (`axum`, `reqwest`, `serde_json`, `ring`, `tokio-postgres`, `flutter_bloc`, `equatable`, `dio`, `go_router`, `material_ui`, `tabler_icons_plus`). **Zero new dependencies** in any `Cargo.toml` or `app/pubspec.yaml`.  
**Storage**: Postgres `agenda` table (AES-256-GCM sealed JSON blob via `settings::seal`/`open`) + existing `notes` and `google_tokens` tables; device local KV (`"agenda"`, `"agenda_pending"`) in `core` and `DioCacheInterceptor` HTTP cache in Flutter.  
**Testing**:
- `cargo test -p sorarin-server` (scoped `agenda` / `settings` / `calendar` tests)
- `cargo test -p sora-core --lib` (`calendar`, `lists`, `tools`, `agent`)
- `flutter test test/features/agenda test/features/todo`
**Target Platform**: Android phone (full UI + Google Calendar OAuth connect), Desktop (full UI + built-in Agenda + server sync), Glasses (Sora `kalender` + `daftar` via shared `core`).  
**Project Type**: Multi-device client (`app` + `core` + `hub`) + Rust `server`  
**Performance Goals**: Instant first-frame `/agenda` load from memory/HTTP cache; `0` Google Calendar API calls on `GET /agenda` and `kalender list`.  
**Constraints**:
- Zero new `Cargo.toml` or `app/pubspec.yaml` dependencies.
- Build rules: arm64-only Android builds with patched `rinf` cargokit; Cargo parallelism ≤ 2; MSVC + `LIBCLANG_PATH=C:\Program Files\LLVM\bin` for Windows host builds.
- Glasses NVS local keys ≤ 15 chars (`"agenda"`, `"agenda_pending"`).
- Plain everyday Bahasa Indonesia for all user-facing strings and errors.
**Scale/Scope**: Personal schedule (hundreds to low thousands of events & dated tasks per account, well within 1 MB `/agenda` and 256 KB `/notes` limits).

## Constitution Check

*GATE: Must pass before implementation.*

| Principle | Check & Alignment |
|---|---|
| **I. Evidence Before Conclusions** | Every server sync edge case (`410 Gone`, `X-Skip-Calendar-Sync: 1`, `X-Timezone-Offset`, `TodoItem` diffing), core tool behavior, and Flutter widget/cubit flow will be verified with targeted unit/integration tests and live phone verification before declaring done. |
| **II. Smallest Complete Change** | Reuses `settings::seal`/`open`, `Db::blob`/`set_blob`, `calendar::access_token` / `client`, `core/src/time.rs`, `ApiClient` + `DioCacheInterceptor`, `TodoRepository`, and `theme.dart` / `Readable` / `dialogs.dart`. Removes duplicated `remind_due` / `_calendar.remind` client hacks instead of layering on top. Zero new dependencies. |
| **III. The Owner's Privacy** | All Agenda events and `_sync` metadata are sealed per account with AES-256-GCM (`SETTINGS_KEY`). Google refresh tokens remain exclusively on the server. Tainted Sora turns (`baca_lampiran`) pass `X-Skip-Calendar-Sync: 1` so untrusted content cannot push to Google Calendar. |
| **IV. One Codebase, Three Devices** | Built-in Agenda and 2-way sync live in `server` + `core` (`kalender` and `daftar`), so phone, desktop, and glasses read/write the exact same schedule. `TodoItem` `gcal_id`/`gcal_hash` schema is updated in lockstep across `server`, `core`, and `app`. |
| **V. Plain Indonesian for Users** | All Agenda UI labels, manual Indonesian weekday/month headers, bottom sheet fields, empty states, Sora tool prompt guidance, and error messages use everyday Bahasa Indonesia without HTTP codes, URLs, or service names. |

**Gate Result**: PASS — zero constitution violations.

## Project Structure

### Documentation (this feature)

```text
docs/superpowers/specs/2026-12-01-agenda-design.md
specs/007-agenda/
├── spec.md                    # User stories, scenarios, edge cases, requirements
├── plan.md                    # This file
├── data-model.md              # Exact JSON schemas for agenda, _sync, TodoItem, Flutter models
├── contracts/
│   └── agenda-api.md          # HTTP contracts for /agenda, /agenda/sync, /notes sync hook & headers
└── tasks.md                   # Ordered implementation checklist
```

### Source Code (repository root)

```text
server/
├── migrations/001_init.sql             # Add `agenda` table
├── src/db.rs                           # Add `"agenda"` to `Db::blob_table`
├── src/settings.rs                     # `item_ok` (+gcal_id, gcal_hash); `notes_put` sync hook + headers; expose `load`/`merge` helpers
├── src/calendar.rs                     # Expose token/API helpers for `agenda.rs`
├── src/agenda.rs                       # NEW: `GET/PUT /agenda`, `POST /agenda/sync`, 2-way Google sync (`syncToken`, `410 Gone`), tests
└── src/main.rs                         # Register `/agenda` and `/agenda/sync` routes + `mod agenda`

core/
├── src/lists.rs                        # `Item` (+gcal_id, gcal_hash); send `X-Timezone-Offset` & `X-Skip-Calendar-Sync`; update cache from PUT reply
├── src/calendar.rs                     # Use `/agenda` + `/notes`, local KV `"agenda"`/`"agenda_pending"` offline queue
├── src/tools.rs                        # Remove `remind_due`; pass `remind` flag to `lists` for `X-Skip-Calendar-Sync`
├── src/agent.rs                        # Add `kalender` bullet to `system_prompt`; fix stale phone-only text
└── src/slash.rs                        # Verify `/jadwal` works with updated `kalender`

app/native/hub/src/actors/
├── phone/host.rs                       # Emit `changed("agenda")` / `changed("todo")`; fix stale `sysinfo` text
└── desktop.rs                          # Emit `changed("agenda")` / `changed("todo")` consistently
firmware/src/engine.rs                  # Fix stale `sysinfo` text (mirroring `phone/host.rs`)

app/lib/
├── app/
│   ├── router.dart                     # Add `/agenda` route
│   ├── services.dart                   # Wire `AgendaRepository` + `followSora`
│   ├── app.dart                        # Provide `AgendaRepository`
│   └── app_cubit.dart                  # `prefetch()` and `signOut()` for `AgendaRepository`
├── features/
│   ├── home/view/widgets/home_drawer.dart   # Add `Agenda` (`/agenda`) tile
│   ├── calendar/data/calendar_repository.dart # Trigger `POST /agenda/sync` after `connect()`
│   ├── todo/
│   │   ├── data/todo_item.dart         # Add optional `gcalId`, `gcalHash`
│   │   ├── data/todo_repository.dart   # Send `X-Timezone-Offset`, update `_memory` from PUT reply, `followSora`
│   │   └── bloc/todo_list_cubit.dart   # Remove `_calendar.remind()` & `needCalendar`
│   └── agenda/                         # NEW feature module
│       ├── data/
│       │   ├── agenda_event.dart       # `AgendaEvent` & `AgendaDisplayItem` models
│       │   └── agenda_repository.dart  # `/agenda`, `/agenda/sync`, cache, `followSora`
│       ├── bloc/
│       │   └── agenda_cubit.dart       # Monthly/weekly view, selected date, optimistic CRUD, sync
│       └── view/
│           ├── agenda_page.dart        # Main `/agenda` screen + sync/connect controls
│           └── widgets/
│               ├── calendar_grid.dart  # Monthly grid + weekly strip toggle
│               ├── agenda_day_list.dart # Unified Agenda events + dated To-dos with checkboxes
│               └── agenda_sheet.dart   # Add/edit/delete Agenda event bottom sheet

app/test/features/
├── agenda/                             # NEW: model, repository, cubit, widget tests
└── todo/                               # Update/add tests for `gcal_id`/`gcal_hash` serialization
```

**Structure Decision**: Extends the existing `server/` + `core/` + `app/lib/features/<feature>/{data,bloc,view}` architecture used by `memos`, `finance`, and `todo`. No new packages or architectural layers.

## Complexity Tracking

None.
