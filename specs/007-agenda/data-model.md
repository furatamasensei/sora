# Data Model: Agenda & 2-Way Google Calendar Sync

All server-stored account blobs are JSON objects sealed per account (`sub`) using AES-256-GCM (`server/src/settings.rs::seal`).

---

## 1. Postgres `agenda` Table (`server/migrations/001_init.sql`)

```sql
CREATE TABLE IF NOT EXISTS agenda (
    sub        text PRIMARY KEY,
    blob       bytea NOT NULL,
    updated_at bigint NOT NULL
);
```

Registered in `server/src/db.rs::Db::blob_table` as `"agenda" => Ok("agenda")`.

---

## 2. Sealed `agenda` Blob Schema

The decrypted `agenda` blob is a JSON object mapping keys to values:

```json
{
  "_sync": {
    "sync_token": "CND...xyz",
    "last_synced": 1764547200,
    "tz_offset": 25200,
    "deleted_gcal_ids": ["abc123def"]
  },
  "ag1764547200000": {
    "title": "Meeting tim",
    "start": "2026-12-02T05:00",
    "end": "2026-12-02T06:00",
    "all_day": false,
    "location": "Kantor",
    "desc": "Bahas rilis 007",
    "notify_minutes_before": 15,
    "gcal_id": "e9a8b7c6",
    "gcal_hash": "a1b2c3d4e5f60718",
    "updated": 1764547200
  }
}
```

### 2.1 `AgendaEvent`

- **Key (`id`)**: `1..=64` characters matching `[A-Za-z0-9_-]`, never `"_sync"`.
  - Locally created events use `ag<unix_ms>` (with `_<n>` suffix if needed).
  - Events pulled from Google Calendar without a pre-existing Sorarin id use `gc_<sanitized_gcal_id>` (truncated/mapped to `[A-Za-z0-9_-]` within 64 chars).

| Field | Type | Required | Rules & Defaults |
|---|---|---|---|
| `title` | string | Yes | Trimmed, 1–200 characters |
| `start` | string | Yes | Local ISO `YYYY-MM-DD` (when `all_day: true`) or `YYYY-MM-DDTHH:MM` (when timed) |
| `end` | string | Yes | Local ISO `YYYY-MM-DD` (exclusive next day for all-day) or `YYYY-MM-DDTHH:MM` |
| `all_day` | bool | No | Defaults to `false` (or inferred `true` if `start.len() == 10`) |
| `location` | string | No | Optional place, ≤ 300 characters |
| `desc` | string | No | Optional description/notes, ≤ 2000 characters |
| `notify_minutes_before` | integer | No | `0..=40320` (up to 4 weeks, matching Google Calendar limit) |
| `gcal_id` | string | No | Google Calendar primary event id (`[A-Za-z0-9_-]+`) |
| `gcal_hash` | string | No | Canonical sync hash (see §5) |
| `recurrence` | string[] | No | Optional RRULE/EXDATE strings (e.g. `["RRULE:FREQ=WEEKLY;BYDAY=MO"]`), allowed by `agenda_ok` |
| `updated` | integer | No | Unix seconds of last local or synced change |

**Server validation (`agenda_ok`)**:
- Value must be `null` (delete) or an object containing only the allowed keys above.
- No unknown keys allowed.
- Key `"_sync"` is forbidden in `PUT /agenda` payloads (`400 Bad Request`).

### 2.2 `_sync` (`SyncMeta`) — Server-Only Metadata

Stored inside the sealed `agenda` blob under key `"_sync"`. **Stripped** before returning JSON in `GET /agenda`, `PUT /agenda`, and `POST /agenda/sync`.

| Field | Type | Required | Description |
|---|---|---|---|
| `sync_token` | string | No | Google Calendar `nextSyncToken` from the latest completed pull |
| `last_synced` | integer | No | Unix seconds of the latest completed sync |
| `tz_offset` | integer | No | Last known user UTC offset in seconds (default `25200` = `+07:00` WIB) |
| `deleted_gcal_ids` | string[] | No | `gcal_id`s deleted locally while Google Calendar was disconnected/unreachable, flushed on next sync |

---

## 3. `TodoItem` Extensions (`/notes` Blob)

`TodoItem` exists in three places (`server/src/settings.rs::item_ok`, `core/src/lists.rs::Item`, `app/lib/features/todo/data/todo_item.dart::TodoItem`). Existing keys (`text`, `done`, `due`, `tags`, `by`, `sub`, `att`, `desc`) remain unchanged, with two new optional fields allowed on both top-level tasks and 1-level subtasks:

```json
{
  "text": "Bayar listrik",
  "due": "2026-12-03T09:00",
  "gcal_id": "td_12345abc",
  "gcal_hash": "9f8e7d6c5b4a3210"
}
```

| Field | Type | Required | Description |
|---|---|---|---|
| `gcal_id` | string | No | Linked Google Calendar event id (`[A-Za-z0-9_]+`). Omitted when unsynced or when `due` is absent. |
| `gcal_hash` | string | No | Canonical sync hash (see §5). Omitted when empty/unsynced. |

**Backward compatibility**:
- Plain-string items (`"beli susu"`) remain valid and serialize as plain strings whenever `done == false`, `due`, `tags`, `by`, `sub`, `att`, `desc`, `gcal_id`, and `gcal_hash` are all empty/absent.
- Clients MUST preserve `gcal_id` and `gcal_hash` on `TodoItem` edits (e.g., toggling `done`, renaming, changing `due`, editing tags/desc) so the server knows whether to `PATCH` or `DELETE` the existing Google event instead of creating duplicates. When a user clears `due` in the app or core, `gcal_id` and `gcal_hash` may still be cleared by the server's `PUT /notes` sync hook (or cleared on sync when `due` is absent).

---

## 4. Dated To-do → Google Calendar Event Mapping

For every item (top-level task or 1-level subtask) across all lists in `/notes` where `due` is non-empty:

| `TodoItem.due` format | Google Calendar `start` | Google Calendar `end` | Google `reminders` |
|---|---|---|---|
| `YYYY-MM-DDTHH:MM` (timed) | `{"dateTime": "<YYYY-MM-DDTHH:MM:00±HH:MM>"}` | `{"dateTime": "<start + 1 hour>"}` | `{"useDefault": false, "overrides": [{"method": "popup", "minutes": 0}]}` |
| `YYYY-MM-DD` (all-day) | `{"date": "<YYYY-MM-DD>"}` | `{"date": "<next_day(YYYY-MM-DD)>"}` | Default (`useDefault: true` or omitted) |

- Google `summary` = `TodoItem.text`.
- Google `description` = `TodoItem.desc` (if non-empty).

---

## 5. Canonical `gcal_hash` Calculation

To prevent redundant `PATCH` calls and accurately detect local vs remote edits:
- Compute a deterministic SHA-256 digest (first 16 hex chars or full 64 hex chars) over canonical fields separated by `\n`:
  - For **AgendaEvent**: `title | start | end | all_day | location | desc | notify_minutes_before`
  - For **Dated TodoItem**: `text | due | desc`
- Note: `TodoItem.done` is intentionally excluded from `gcal_hash` so checking/unchecking a To-do does not issue unnecessary Google Calendar `PATCH` requests.
- On sync:
  - Local item has `gcal_id == None` → `POST` to Google, store `gcal_id` & `gcal_hash`.
  - Local item has `gcal_id != None` and `compute_hash(item) != item.gcal_hash` → `PATCH` Google event, store new `gcal_hash`.
  - Pull from Google: update local fields from Google event and set `gcal_hash = compute_hash(updated_item)` so the next sync does not immediately re-push it.

---

## 6. Flutter Domain Models (`app/lib/features/agenda/data/agenda_event.dart`)

```dart
class AgendaEvent extends Equatable {
  final String id;
  final String title;
  final DateTime start;
  final DateTime end;
  final bool allDay;
  final String location;
  final String desc;
  final int? notifyMinutesBefore;
  final String? gcalId;
  final String? gcalHash;
  final int? updated;
}
```

Unified UI list projection for a selected date (`AgendaDisplayItem`):
- **Event variant**: wraps `AgendaEvent`.
- **Todo variant**: wraps `{ String listName, List<String> path, TodoItem item }` so tapping the checkbox calls `TodoRepository.update(listName, ...)` and tapping the row can open `TodoTaskPage` (`/todo/task`).
