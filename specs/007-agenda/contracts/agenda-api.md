# Contract: Agenda & Sync HTTP API

All endpoints below sit under the server's `require_caller` middleware (`Authorization: Bearer <session_or_paired_device_token>`).

---

## Common Headers

| Header | Applies To | Format & Behavior |
|---|---|---|
| `X-Timezone-Offset` | `PUT /agenda`, `POST /agenda/sync`, `PUT /notes` | Optional signed integer seconds from UTC (e.g., `25200` for UTC+7 WIB, `-18000` for UTC-5). When provided and valid (`-43200..=50400`), persisted in `_sync.tz_offset`. Defaults to persisted `_sync.tz_offset`, else `25200`. |
| `X-Skip-Calendar-Sync` | `PUT /notes` | When `"1"` or `"true"`, `PUT /notes` saves `/notes` to Postgres (`notes` table) and skips pushing changes to Google Calendar. Used by `core` during tainted Sora turns (`baca_lampiran`). |

---

## 1. `GET /agenda`

Returns the account's built-in Agenda events from the sealed `agenda` table. **Makes 0 Google Calendar API calls.**

- **Auth**: Session JWT or paired glasses device JWT (`Caller`).
- **Response `200 OK`**:
  ```json
  {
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
  - Returns `{}` when the account has no Agenda events yet.
  - Internal `"_sync"` key is **always stripped** from the response.

---

## 2. `PUT /agenda`

Merges top-level event entries into the account's `agenda` blob (`{id: event | null}`; `null` deletes an entry) and auto-syncs affected events to Google Calendar if connected.

- **Auth**: Session JWT or paired glasses device JWT (`Caller`).
- **Body limit**: `1024 * 1024` (1 MB).
- **Headers**: `X-Timezone-Offset` (optional).
- **Request Body**:
  ```json
  {
    "ag1764547200000": {
      "title": "Meeting tim",
      "start": "2026-12-02T05:00",
      "end": "2026-12-02T06:00",
      "all_day": false,
      "location": "Kantor",
      "notify_minutes_before": 15,
      "updated": 1764547200
    },
    "ag1764500000000": null
  }
  ```
- **Validation (`400 Bad Request`)**:
  - Body must be a JSON object.
  - Every key must match `id_ok` (`1..=64` chars `[A-Za-z0-9_-]`) and MUST NOT equal `"_sync"`.
  - Every value must be `null` or pass `agenda_ok` (see [data-model.md](../data-model.md)).
- **Sync Behavior**:
  1. For each key set to `null`: if the existing event in `agenda` had a `gcal_id`, record that `gcal_id` for Google deletion.
  2. Save the merged `agenda` blob (including updated `_sync.tz_offset` and any pending deletions) to Postgres first so local state is durable.
  3. If Google Calendar is connected (`google_tokens` exists for `sub`):
     - Push `POST` (new events without `gcal_id`), `PATCH` (events with `gcal_id` whose `gcal_hash` changed), and `DELETE` (deleted `gcal_id`s, treating Google `404`/`410` as already deleted).
     - Update `gcal_id`, `gcal_hash`, and clear flushed `deleted_gcal_ids`, then re-seal `agenda`.
     - If Google Calendar returns an error or network fails (or token was revoked), log/keep pending changes in `agenda` (`deleted_gcal_ids` / missing `gcal_id` / stale `gcal_hash`) and **still return `200 OK`**.
- **Response `200 OK`**: Full merged `{id: AgendaEvent}` map (with `"_sync"` stripped and any newly assigned `gcal_id`/`gcal_hash` included).

---

## 3. `POST /agenda/sync`

Runs an explicit 2-way incremental sync between Sorarin (`agenda` + `/notes` dated To-dos) and Google Calendar `primary`.

- **Auth**: Session JWT or paired glasses device JWT (`Caller`).
- **Headers**: `X-Timezone-Offset` (optional).
- **Request Body**: Empty or `{}`.
- **Responses**:
  - `409 Conflict`: `{"error": "calendar not connected"}` when the user has not connected Google Calendar or revoked OAuth access.
  - `502 Bad Gateway`: `{"error": "google: ..."}` if Google Calendar API is unreachable or returns an unexpected upstream failure during pull.
  - `200 OK`:
    ```json
    {
      "events": {
        "ag1764547200000": { "..." : "..." }
      },
      "notes_updated": true,
      "synced_at": 1764547300
    }
    ```
    - `events`: Full current `{id: AgendaEvent}` map (with `"_sync"` stripped).
    - `notes_updated`: `true` if `/notes` was modified during sync (e.g., `gcal_id`/`gcal_hash` assigned or remote Google edit/cancellation reconciled onto a `TodoItem`).
    - `synced_at`: Unix seconds timestamp of completion.

### `POST /agenda/sync` Execution Order

1. **Ensure Google access token**: Load & refresh via `calendar::access_token` (returns `409` if unconnected/revoked).
2. **Push Agenda deletions & changes**:
   - Flush `_sync.deleted_gcal_ids` via `DELETE /events/{gcal_id}` (404/410 treated as success).
   - Push Agenda events without `gcal_id` (`POST`) or with `compute_hash != gcal_hash` (`PATCH`).
3. **Push dated To-dos (`/notes`)**:
   - Traverse all lists, top-level items, and 1-level subtasks:
     - Has `due` & no `gcal_id` → `POST` to Google (`YYYY-MM-DDTHH:MM` = 1h timed + popup 0m; `YYYY-MM-DD` = all-day `date`..next day), store `gcal_id` & `gcal_hash` on `TodoItem`.
     - Has `due` & `gcal_id` & `compute_hash != gcal_hash` → `PATCH` Google, update `gcal_hash`.
     - No `due` & has `gcal_id` → `DELETE` Google event, clear `gcal_id` & `gcal_hash`.
4. **Pull Google Calendar changes (`syncToken`)**:
   - If `_sync.sync_token` exists: `GET /events?syncToken={token}&showDeleted=true&maxResults=250` (and `pageToken` while `nextPageToken` exists).
   - If `_sync.sync_token` is absent OR Google responds **`410 Gone`**:
     - Clear `_sync.sync_token`.
     - Run full initial sync: `GET /events?showDeleted=true&maxResults=250` (no `singleEvents`/`timeMin`/`timeMax` since Google API v3 refuses `nextSyncToken` with `singleEvents=true`; paginated via `pageToken`) to collect events and obtain `nextSyncToken`.
   - For each pulled Google event `ev`:
     - Ignore `ev` if it matches a `gcal_id` just pushed in step 2/3 with identical hash.
     - If `ev.id` matches a `TodoItem.gcal_id` in `/notes`:
       - `ev.status == "cancelled"` → clear `due`, `gcal_id`, `gcal_hash` on that `TodoItem` (mark `notes_updated = true`).
       - Otherwise → update `TodoItem.text` (from `summary`, if non-empty), `TodoItem.due` (mapped to local `YYYY-MM-DD` or `YYYY-MM-DDTHH:MM` using `tz_offset`), `TodoItem.desc` (from `description` if present), and `gcal_hash` (mark `notes_updated = true`).
     - Else (Agenda event):
       - `ev.status == "cancelled"` → remove matching `AgendaEvent` from `agenda` if present.
       - Otherwise → upsert `AgendaEvent` (reuse existing key matching `gcal_id` or create `gc_<id>`, preserving optional `recurrence`), setting `gcal_hash = compute_hash`.
5. **Persist**: Save `_sync.sync_token = nextSyncToken`, `_sync.last_synced = now()`, seal `agenda` (and `notes` if `notes_updated`).

---

## 4. `PUT /notes` Sync Hook (`server/src/settings.rs`)

Extends existing `PUT /notes` (`{list_name: [TodoItem]}`):

- **Validation**: `item_ok` permits optional `"gcal_id"` (string) and `"gcal_hash"` (string) on tasks and 1-level subtasks.
- **Headers**:
  - `X-Timezone-Offset` (optional, defaults to `_sync.tz_offset` / `25200`).
  - `X-Skip-Calendar-Sync`: if `"1"` or `"true"`, save `/notes` and return `200 OK` immediately without touching Google Calendar.
- **Sync Behavior (when `X-Skip-Calendar-Sync` is NOT set)**:
  1. Load previous `/notes` map (`prev`) before applying `update`.
  2. Collect all `gcal_id`s present in `prev` within the lists named in `update` that are absent in the post-merge list (either item deleted or `due` cleared) → these `gcal_id`s are scheduled for Google deletion.
  3. Persist merged `/notes` to Postgres (`notes` table).
  4. If Google Calendar is connected:
     - Delete removed `gcal_id`s on Google (or record in `agenda._sync.deleted_gcal_ids` on transient Google error).
     - For every item/subtask in the updated lists with non-empty `due`: `POST` if `gcal_id` is absent, or `PATCH` if `compute_hash != gcal_hash`, updating `gcal_id` & `gcal_hash` on the `TodoItem` and re-saving `/notes` if any changed.
     - Google errors are non-fatal to `PUT /notes`: the local `/notes` save always returns `200 OK`.
- **Response `200 OK`**: Full merged `/notes` map (including any newly written `gcal_id`/`gcal_hash`).

---

## 5. Compatibility with Existing `/calendar/*` Endpoints

- `GET /calendar/status` (`{"connected": bool}`) and `POST /calendar/connect` (`{"code": "..."}` → `{"connected": true}`) remain unchanged (`server/src/calendar.rs`).
- `ANY /calendar/{*path}` remains available for backwards compatibility, though `core` and `app` migrate all schedule reads/writes to `/agenda`, `/agenda/sync`, and `/notes`.
