# Agenda: Built-in Encrypted Schedule, Dated To-dos, and 2-Way Google Calendar Sync

## Intent

Sora needs a first-class built-in Agenda that works immediately for every user—offline, on every device (phone, desktop, glasses), and without requiring Google Calendar. Reading the schedule must make zero Google Calendar API calls. When the user chooses to connect Google Calendar, Agenda events and dated To-dos sync both ways incrementally (`syncToken`), keeping Sorarin and Google Calendar consistent without duplicate reminders or stale entries.

## Goals

- **Built-in encrypted Agenda (`agenda` table)**: Store per-account events sealed with AES-256-GCM on the Sorarin server, cached locally on devices for instant reads and offline resilience.
- **Unified schedule (Agenda + dated To-dos)**: Show Agenda events and all dated To-dos (tasks and 1-level subtasks across all `/notes` lists) together in both Sora's `kalender` tool and the Flutter `/agenda` screen.
- **2-way Google Calendar sync**: Push Agenda events and dated To-dos to Google Calendar; pull external Google Calendar additions, edits, and cancellations into Agenda via incremental `syncToken` (resetting on `410 Gone`).
- **Automatic + manual sync with taint safety**: Auto-sync on create/update/delete from both Sora voice/chat and the Flutter app, plus a manual Sync button; skip Google Calendar sync when `X-Skip-Calendar-Sync: 1` is sent during tainted Sora turns (`baca_lampiran`).
- **Plain Indonesian UI & zero new dependencies**: New `/agenda` page in `HomeDrawer` with monthly grid, weekly view toggle, daily unified list, interactive To-do checkboxes, add/edit/delete bottom sheet, and Google Calendar connect/sync controls—using only existing crates and Flutter packages.

## Non-goals

- Multiple Google Calendars or calendar selection (primary calendar only, matching `server/src/calendar.rs`).
- Complex recurrence rule editors (RRULE UI) inside Sorarin; recurring Google events expand during initial pull or keep their Google summary/start/end.
- Pushing To-do completion status (`done`) as a Google Calendar deletion or mutation (completing a To-do updates its checkbox in Sorarin; deleting the To-do or clearing its `due` removes the Google event).

## Approaches Considered

### Approach A (Chosen): Server-owned sealed `agenda` blob + server-side 2-way `syncToken` sync + `PUT /notes` sync hook
- **How it works**: New `agenda` table (same AES-256-GCM pattern as `notes`/`memos`/`finance`), with `GET /agenda`, `PUT /agenda`, `POST /agenda/sync`, and a sync hook in `PUT /notes`. Google OAuth refresh tokens stay on the server (`google_tokens`). `TodoItem` gains optional `gcal_id` and `gcal_hash` across server, core, and app. Core's `kalender` tool reads/writes `/agenda` (with local KV cache + `agenda_pending` queue) and reads `/notes` for unified `list`.
- **Trade-offs**: Centralizes all Google Calendar API calls and token management on the server so phone, desktop, and glasses share identical behavior with zero OAuth secrets on clients. Slightly increases server responsibility during `PUT /agenda` and `PUT /notes`, mitigated by keeping local Sorarin saves authoritative (a failed/disconnected Google sync never fails a local write).

### Approach B: Client-side (Flutter) Google Calendar sync + local cache
- **Rejected**: Breaks Constitution IV (*One Codebase, Three Devices*)—desktop and glasses would either lack sync or reimplement it, and OAuth refresh tokens would have to leave the server or require a separate proxy dance for every `syncToken` step.

### Approach C: Store Agenda events inside `/notes` or `/memos`
- **Rejected**: `/notes` enforces checklist `Item` schemas (`text`, `done`, `due`, `sub`, `att`) and `/memos` enforces free-text Markdown notes (`body`, `folder`). Mixing calendar fields (`start`, `end`, `all_day`, `location`, `notify_minutes_before`) and `_sync` metadata into either blob complicates validation and risks hitting the 256 KB `/notes` limit.

## Architecture

1. **Server (`server/`)**:
   - `migrations/001_init.sql` & `db.rs`: Add `agenda` table (`sub PK, blob bytea, updated_at bigint`) and `"agenda"` in `Db::blob_table`.
   - `settings.rs`: Extend `item_ok` to allow optional `gcal_id` (string) and `gcal_hash` (string) on tasks and subtasks. Hook `notes_put` to detect added/updated/removed dated To-dos and run Google Calendar push sync unless `X-Skip-Calendar-Sync: 1` is present, honoring `X-Timezone-Offset`.
   - `calendar.rs`: Expose internal helpers for checking connection, obtaining access tokens, and calling Google Calendar API (keeping `/calendar/connect`, `/calendar/status`, `/calendar/{*path}` working).
   - `agenda.rs` & `main.rs`: Implement `GET /agenda`, `PUT /agenda`, `POST /agenda/sync` with AES-256-GCM sealing, `_sync` metadata management (`sync_token`, `last_synced`, `tz_offset`, `deleted_gcal_ids`), 2-way reconciliation, and `410 Gone` recovery.
2. **Rust Core (`core/`) & Hub (`app/native/hub/`, `host/`)**:
   - `core/src/lists.rs`: Add optional `gcal_id` and `gcal_hash` to `Item`, send `X-Timezone-Offset` and optional `X-Skip-Calendar-Sync: 1` on `PUT /notes`, and update local `daftar` cache from server's `PUT /notes` response.
   - `core/src/calendar.rs`: Point `kalender` tool to `/agenda` (with local `"agenda"` + `"agenda_pending"` KV offline queue). `list` merges `/agenda` events and dated `/notes` items. `add`/`remind`/`update`/`delete` mutate `/agenda`.
   - `core/src/tools.rs` & `core/src/agent.rs`: Remove `remind_due` (superseded by server `PUT /notes` sync hook); pass `remind` flag through to `lists` so tainted turns send `X-Skip-Calendar-Sync: 1`. Add a `kalender` routing bullet to `Agent::system_prompt` and remove stale "phone-only" wording (`agent.rs`, `phone/host.rs`, `firmware/src/engine.rs`).
   - `app/native/hub/src/actors/phone/host.rs` & `desktop.rs`: Emit `ChatEvent(kind: "changed", text: "agenda" | "todo")` when `kalender` or `daftar` runs so Flutter refreshes immediately.
3. **Flutter App (`app/`)**:
   - `features/todo/`: Add `gcal_id` / `gcal_hash` to `TodoItem`; `TodoRepository` sends `X-Timezone-Offset` and updates `_memory` from `PUT /notes` responses; `TodoListCubit` stops calling `_calendar.remind()` and removes `needCalendar` snackbar.
   - `features/calendar/data/calendar_repository.dart`: Expose `connect()` + trigger initial `POST /agenda/sync` upon connection.
   - `features/agenda/`: New `AgendaEvent` model, `AgendaRepository` (memory + disk cache + `followSora` stream + `GET /agenda`, `PUT /agenda`, `POST /agenda/sync`), `AgendaCubit` (optimistic updates, view mode, selected date, sync state), and `AgendaPage` (`/agenda` in `HomeDrawer` & `router.dart`) with monthly grid, weekly view toggle, daily unified list, interactive To-do checkboxes, and event bottom sheet.
   - `app/services.dart` & `app/app_cubit.dart`: Wire `AgendaRepository` into `Services`, `MultiRepositoryProvider`, `prefetch()`, and `signOut()`.

## Data Model

- **Agenda event (`agenda` blob)**:
  `{ "title", "start", "end", "all_day"?, "location"?, "desc"?, "notify_minutes_before"?, "gcal_id"?, "gcal_hash"?, "updated"? }`
  - `start` / `end`: `YYYY-MM-DD` (all-day; `end` exclusive next day like Google Calendar) or local `YYYY-MM-DDTHH:MM` (timed).
- **Internal `_sync` entry (reserved key in `agenda` blob, stripped from `GET /agenda`)**:
  `{ "sync_token"?: string, "last_synced"?: u64, "tz_offset"?: i32, "deleted_gcal_ids"?: [string] }`
- **Dated `TodoItem` (`/notes` blob)**:
  Existing `Item` keys + optional `"gcal_id"` and `"gcal_hash"`.

## Edge Cases

- **Google `410 Gone`**: `syncToken` expired or invalidated → clear `sync_token`, run full initial `events.list` pull, save new `nextSyncToken`.
- **Google Calendar disconnected or revoked**: `GET /agenda` and `PUT /agenda` / `PUT /notes` continue working normally without errors; `POST /agenda/sync` returns `409` (`calendar not connected`), which the Flutter UI renders in plain Bahasa Indonesia.
- **Offline writes**: `core` queues unsynced agenda changes in `"agenda_pending"` (≤ 15-char NVS key); Flutter `PUT /agenda` / `PUT /notes` reverts optimistic UI with `"Gagal menyimpan ke server"` if offline, while `GET /agenda` serves cached data from `DioCacheInterceptor`.
- **Tainted Sora turns (`baca_lampiran`)**: `kalender` allows only `list`; `daftar` passes `X-Skip-Calendar-Sync: 1` on `PUT /notes` so untrusted attachment content cannot push events to Google Calendar.
- **Clearing/deleting a dated To-do**: Comparing pre-PUT vs post-PUT `/notes` detects removed `gcal_id`s and deletes the corresponding Google Calendar event (or queues it in `_sync.deleted_gcal_ids` if offline/disconnected).
- **Timezone differences**: Clients send `X-Timezone-Offset` (seconds from UTC); server persists last known `tz_offset` in `_sync` (default `25200` for WIB) to convert between local ISO strings and Google RFC 3339 timestamps.

## Constraints

- Zero new dependencies in `Cargo.toml` (`server`, `core`, workspace) or `app/pubspec.yaml`.
- All user-facing UI, Sora replies, and error messages MUST be in plain everyday Bahasa Indonesia (Constitution V).
- All server data blobs sealed per account with AES-256-GCM (`SETTINGS_KEY`, Constitution III).
- Glasses NVS compatibility: local KV keys ≤ 15 chars (`"agenda"`, `"agenda_pending"`).
