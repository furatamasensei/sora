# Feature Specification: Agenda & 2-Way Google Calendar Sync

**Feature Branch**: `007-agenda`  
**Created**: 2026-12-01  
**Status**: Draft  
**Input**: Built-in encrypted Agenda (`agenda` table) with offline/unconnected support, unified Agenda + dated To-do view across `/agenda` UI and Sora, 2-way incremental Google Calendar sync (`syncToken`, `410 Gone` reset), auto-sync on mutations with `X-Skip-Calendar-Sync: 1` taint guard, plain Bahasa Indonesia UI, and zero new dependencies.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Manage Built-in Schedule Without Google Calendar (Priority: P1)

The owner asks Sora by voice or chat ("besok jam 5 pagi ada meeting sama Andi di kantor", "hari ini jadwalku apa?", "geser meeting jadi jam 6", "hapus meeting besok") or edits events in the app. Everything is saved encrypted in the Sorarin account (`agenda`), so reading the schedule makes zero Google Calendar API calls and works even when Google Calendar is not connected or when the device is offline. Asking for today's or this week's schedule shows both Agenda events and dated To-do items together.

**Why this priority**: Built-in Agenda is the core foundation—users must have a fast, private, reliable schedule on phone, desktop, and glasses regardless of Google Calendar connection status.

**Independent Test**: Without connecting Google Calendar, create, list, update, and delete an Agenda event via Sora `kalender` and via `GET/PUT /agenda`, plus add a dated To-do in `daftar`; verify `kalender list` returns both the event and the dated To-do, and verify zero outbound calls are made to Google Calendar.

**Acceptance Scenarios**:

1. **Given** Google Calendar is NOT connected, **When** the user tells Sora "besok jam 5 pagi ada meeting" (or calls `PUT /agenda`), **Then** the event is stored encrypted in the server's `agenda` table with a 1-hour default duration (`05:00`–`06:00`) and confirmed in plain Indonesian without mentioning Google Calendar.
2. **Given** an Agenda event `"Meeting"` on `2026-12-02T09:00` and a To-do task `"Bayar listrik"` due `2026-12-02T14:00` (and a subtask `"Beli token"` due `2026-12-02`), **When** the user asks Sora "besok jadwalku apa?", **Then** Sora reads from the built-in store (0 Google Calendar calls) and lists both the meeting and the dated To-do items.
3. **Given** the device is temporarily offline when Sora adds an Agenda event, **When** the user calls `kalender`, **Then** the change is queued locally (`agenda_pending`) and flushed to `PUT /agenda` on the next online call without data loss.
4. **Given** a connected or unconnected account, **When** `GET /agenda` is called, **Then** the server responds from the sealed `agenda` table with zero calls to Google Calendar API and strips internal `_sync` metadata.

---

### User Story 2 - Agenda Screen with Monthly Grid, Weekly Toggle, and Unified Daily List (Priority: P1)

The owner opens **Agenda** from the app drawer (`HomeDrawer`). They see a monthly calendar grid with date indicators, can toggle between monthly and weekly views, tap any date to view that day's unified chronological list of Agenda events and dated To-dos (tasks and 1-level subtasks across all lists), check off To-dos directly from the daily list, and add, edit, or delete Agenda events via a bottom sheet. All labels, dates, empty states, and error messages use plain everyday Bahasa Indonesia.

**Why this priority**: Users need a clear visual calendar surface alongside Sora to inspect their month/week at a glance, manage events manually, and act on dated To-dos in one place.

**Independent Test**: Open `/agenda` from `HomeDrawer`, switch between month and week view, tap a date with both an Agenda event and a dated To-do, toggle the To-do checkbox, and add/edit/delete an Agenda event via the bottom sheet.

**Acceptance Scenarios**:

1. **Given** the user opens `HomeDrawer` and taps **Agenda**, **When** `/agenda` loads, **Then** it renders immediately from cached data (if present) and refreshes from `GET /agenda` and `/notes`, displaying a monthly grid (Sen–Min) with indicator dots on dates that have events or dated To-dos.
2. **Given** the user is on `/agenda`, **When** they tap the weekly view toggle (`Minggu` / `Bulan`), **Then** the monthly grid collapses to the 7-day strip of the selected week and keeps the daily agenda list below.
3. **Given** a selected date has a timed Agenda event (`09:00–10:00`), an all-day Agenda event, and a dated To-do subtask, **When** viewing the daily list, **Then** all-day items and timed items are displayed clearly in chronological order, and tapping the To-do checkbox updates the task's `done` state in `/notes`.
4. **Given** the user taps **Tambah** (or taps an existing Agenda event), **When** they fill/edit title, all-day toggle, start/end date & time, optional location, description, and reminder, and save or delete (after confirmation), **Then** the UI updates optimistically and persists via `PUT /agenda`, rolling back with a plain Indonesian message (`"Gagal menyimpan ke server"`) on failure.
5. **Given** Sora creates or edits an Agenda event or dated To-do via voice/chat, **When** the tool completes, **Then** the hub signals the Flutter app (`changed`) so the Agenda screen reflects the change automatically without manual reload.

---

### User Story 3 - 2-Way Incremental Google Calendar Sync (Priority: P2)

When Google Calendar is connected, Agenda events and all dated To-dos (tasks and 1-level subtasks across all lists in `/notes`) automatically sync to Google Calendar on create, update, and delete. External events created, edited, or cancelled in Google Calendar pull back into Sorarin using incremental `syncToken` (handling `410 Gone` by resetting `syncToken`). A manual Sync button and Google Calendar connect status/control are available on the Agenda page. Tainted Sora turns (`baca_lampiran`) pass `X-Skip-Calendar-Sync: 1` on `PUT /notes` so untrusted attachment reads never trigger Google Calendar pushes.

**Why this priority**: Keeps Sorarin's built-in schedule seamlessly synchronized with the owner's Google Calendar ecosystem while protecting against prompt-injection writes and eliminating duplicate reminder events.

**Independent Test**: Connect Google Calendar, trigger `POST /agenda/sync`, create a timed To-do (`YYYY-MM-DDTHH:MM`), an all-day To-do (`YYYY-MM-DD`), and an Agenda event; verify Google receives a 1-hour timed event (with 0-minute popup reminder) and an all-day event (`date`..next day) with `gcal_id`/`gcal_hash` saved; simulate an external Google edit, cancellation, and `410 Gone` response, and verify reconciliation.

**Acceptance Scenarios**:

1. **Given** Google Calendar is connected, **When** a user or Sora saves a To-do with `due: "2026-12-03T09:00"` (without `X-Skip-Calendar-Sync: 1`), **Then** `PUT /notes` pushes a 1-hour timed event (`09:00`–`10:00` in `X-Timezone-Offset`) with a popup reminder at start (`minutes: 0`) to Google Calendar and stores `gcal_id` and `gcal_hash` on that `TodoItem`.
2. **Given** Google Calendar is connected, **When** a To-do has a date-only `due: "2026-12-05"`, **Then** it syncs to Google Calendar as an all-day event (`start.date: "2026-12-05"`, `end.date: "2026-12-06"`).
3. **Given** a To-do with `gcal_id` has its `due` cleared or is deleted from `/notes`, **When** `PUT /notes` runs, **Then** the server deletes the corresponding event (`gcal_id`) from Google Calendar (or queues it in `_sync.deleted_gcal_ids` if offline).
4. **Given** a Sora turn that called `baca_lampiran` (tainted), **When** `daftar` writes via `PUT /notes`, **Then** it includes `X-Skip-Calendar-Sync: 1` so the server saves `/notes` locally without pushing anything to Google Calendar.
5. **Given** Google Calendar has new, modified, or cancelled events since the last `syncToken`, **When** `POST /agenda/sync` (or an auto-sync) runs, **Then** incremental changes are pulled into `agenda` (and reconciled back to `TodoItem`s matching `gcal_id`), and `nextSyncToken` is stored in `_sync`.
6. **Given** Google Calendar returns HTTP `410 Gone` for an expired `syncToken`, **When** sync runs, **Then** the server clears `sync_token`, falls back to a full sync to rebuild state and obtain a fresh `nextSyncToken`, and completes without surfacing a technical error to the user.

### Edge Cases

- **Google Calendar disconnected or OAuth token revoked**: `GET /agenda`, `PUT /agenda`, and `PUT /notes` succeed locally without error. `POST /agenda/sync` returns `409` (`calendar not connected`), shown in the app as plain Indonesian (`"Google Calendar belum terhubung"`).
- **Desktop Google Calendar connection**: Desktop OAuth cannot issue the Android `serverAuthCode`; on desktop, the Agenda page shows that Google Calendar is linked from the phone app while full built-in Agenda + server-synced Google events still work on desktop.
- **Deleting an Agenda event while Google Calendar is temporarily unreachable**: The server removes the event from `GET /agenda` view and appends its `gcal_id` to `_sync.deleted_gcal_ids` so the next `POST /agenda/sync` deletes it from Google.
- **Google Calendar cancels an event linked to a `TodoItem`**: The pull reconciles by clearing `due`, `gcal_id`, and `gcal_hash` on that `TodoItem` without deleting the user's task text.
- **Client tries to write reserved `_sync` key via `PUT /agenda`**: Rejected with `400 Bad Request`.
- **Timezone mismatch between UTC server and local device**: Devices send `X-Timezone-Offset` (signed integer seconds); server remembers the latest offset in `_sync.tz_offset` (defaulting to `25200` for UTC+7 WIB) so local `YYYY-MM-DD[THH:MM]` values always convert accurately to RFC 3339.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The server MUST persist per-account Agenda data in a dedicated `agenda` Postgres table sealed with AES-256-GCM (`SETTINGS_KEY`), exposed via `GET /agenda`, `PUT /agenda`, and `POST /agenda/sync` to any authenticated caller (session or paired glasses device).
- **FR-002**: `GET /agenda` MUST read solely from the server's `agenda` table (0 Google Calendar API calls) and MUST strip internal `_sync` metadata before returning events.
- **FR-003**: `PUT /agenda` MUST merge `{id: event | null}` updates, validate event fields, reject writes to `_sync`, and automatically push/reconcile changes to Google Calendar when connected without failing the local save if Google Calendar is disconnected or unreachable.
- **FR-004**: `TodoItem` MUST support optional `gcal_id` and `gcal_hash` fields consistently across `server/src/settings.rs` (`item_ok`), `core/src/lists.rs` (`Item`), and `app/lib/features/todo/data/todo_item.dart` (`TodoItem`).
- **FR-005**: `PUT /notes` MUST inspect added, updated, and removed dated To-dos (top-level tasks and 1-level subtasks across all lists) and auto-sync them to Google Calendar when connected—unless the request header `X-Skip-Calendar-Sync: 1` is set—returning the updated `/notes` map containing any assigned `gcal_id` and `gcal_hash`.
- **FR-006**: Dated To-dos with time (`YYYY-MM-DDTHH:MM`) MUST sync to Google Calendar as 1-hour timed events (`start` to `start + 1h`) with a popup reminder at `0` minutes; date-only To-dos (`YYYY-MM-DD`) MUST sync as all-day events (`start.date` to next day `end.date`).
- **FR-007**: `POST /agenda/sync` MUST perform 2-way sync: push pending deletions, local Agenda changes, and unsynced/changed dated To-dos; pull Google Calendar changes incrementally via `syncToken` (paginating `nextPageToken` to `nextSyncToken`); and recover from `410 Gone` by clearing `sync_token` and running a full sync.
- **FR-008**: All write/sync endpoints (`PUT /agenda`, `POST /agenda/sync`, `PUT /notes`) MUST accept `X-Timezone-Offset` (signed seconds from UTC) and persist it in `_sync.tz_offset` (default `25200`).
- **FR-009**: Rust `core` `kalender` tool MUST read/write `/agenda` (with local `"agenda"` and `"agenda_pending"` KV caching for offline support) and `list` MUST include both Agenda events and dated To-dos from `/notes`.
- **FR-010**: `core` MUST pass `X-Skip-Calendar-Sync: 1` on `PUT /notes` during tainted turns (`baca_lampiran`), remove redundant client-side `remind_due` calls, and update `Agent::system_prompt` to clearly route schedule/meeting requests to `kalender` without claiming `kalender` is phone-only.
- **FR-011**: Phone and desktop hub actors MUST emit `ChatEvent(kind: "changed")` notifications when Sora mutates `kalender` (`"agenda"`) or `daftar` (`"todo"`/`"agenda"`) so the Flutter UI refreshes automatically.
- **FR-012**: The Flutter app MUST provide an **Agenda** entry in `HomeDrawer` navigating to `/agenda`, displaying a monthly grid, weekly view toggle, and unified daily list of Agenda events and dated To-dos.
- **FR-013**: Users MUST be able to toggle dated To-do checkboxes directly in the Agenda daily list and create, edit, or delete Agenda events via a bottom sheet with optimistic updates.
- **FR-014**: The Agenda page MUST provide a manual Sync trigger and Google Calendar connect status/action (and trigger an initial `POST /agenda/sync` right after connecting).
- **FR-015**: All UI text, date/time labels, Sora responses, and error messages MUST be in plain everyday Bahasa Indonesia, with zero new dependencies added to `Cargo.toml` or `app/pubspec.yaml`.

### Key Entities

- **AgendaEvent**: A scheduled calendar entry (`title`, `start`, `end`, `all_day`, optional `location`, optional `desc`, optional `notify_minutes_before`, optional `gcal_id`, optional `gcal_hash`, optional `updated`).
- **SyncMeta (`_sync`)**: Server-only sync state stored inside the sealed `agenda` blob (`sync_token`, `last_synced`, `tz_offset`, `deleted_gcal_ids`).
- **DatedTodoEntry**: A projection of any `TodoItem` (task or 1-level subtask across any `/notes` list) that has a non-empty `due`, carrying `gcal_id` and `gcal_hash` for 2-way sync deduplication.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Reading the Agenda (`GET /agenda` and `kalender list`) makes `0` HTTP requests to Google Calendar API and succeeds both offline (from cache) and on accounts without Google Calendar connected.
- **SC-002**: Creating, editing, and deleting a dated To-do or Agenda event while Google Calendar is connected results in exactly 1 corresponding Google Calendar event (no duplicates) with matching `gcal_id` and `gcal_hash`.
- **SC-003**: A tainted Sora turn (`baca_lampiran` followed by `daftar add` with `due`) sends `X-Skip-Calendar-Sync: 1` and makes `0` Google Calendar write requests.
- **SC-004**: An incremental Google Calendar sync encountering `410 Gone` clears the stale `sync_token`, completes a full re-sync, and leaves `agenda` consistent in a single `POST /agenda/sync` call.
- **SC-005**: All affected unit/integration tests in `server`, `core`, and `app` pass with zero new dependencies in `Cargo.toml` or `app/pubspec.yaml`.

## Assumptions

- Only the user's `primary` Google Calendar is synced, matching existing `server/src/calendar.rs` scope (`calendar.events`).
- Desktop OAuth remains ID-only (`openid email profile`); connecting Google Calendar continues to happen on Android, while desktop and glasses benefit from server-side sync automatically once connected.
- Existing `TodoRepository` and `NotesSync` callers handle the optional `gcal_id`/`gcal_hash` keys transparently without breaking plain-string legacy items.
