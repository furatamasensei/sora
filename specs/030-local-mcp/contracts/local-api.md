# Contract: local entries on the sorarin server

Extends `specs/029-mcp-connectors/contracts/connectors-api.md` (same bearer middleware and error shape `{ "error": "<code>" }`). Codes are mapped to plain l10n text, never shown. Local entries live in the same list as connectors.

## Server catalog (const in `actions/connectors.rs`, display half)
`LOCAL = [ { id: "blender", name: "Blender", group: "creative", icon: "blender" }, { id: "roblox_studio", name: "Roblox Studio", group: "creative", icon: "roblox_studio" } ]`. Ids MUST equal the desktop catalog ids (a test on each side asserts the same list `["blender","roblox_studio"]`).

## Changes to 029 routes

### GET /connectors
Local entries come after catalog and custom items, each:
```json
{ "id": "blender", "name": "Blender", "group": "creative", "icon": "blender", "custom": false, "url": null,
  "local": true,
  "state": "available",      // available | setup | connected | needs_open | error   (new: setup, needs_open)
  "supported": true,         // false = this computer's OS has no support (shown as "Belum tersedia")
  "account": null, "tools": 0, "connected_at": null,
  "computer": { "online": true, "name": "Laptop Donny" },   // name null when no computer ever reported
  "steps": [ { "id": "app", "state": "done", "hint": null } ] }
```
State mapping: not enabled → `available`; enabled + host `needs_setup|setting_up` → `setup`; `connected` → `connected`; `app_closed` → `needs_open`; `error` → `error`; enabled but no computer online → keeps the last known state with `computer.online=false`. Non-local items keep `local` absent/false.

### GET /connectors/{id}
As 029 plus for local: `steps` (above) and `actions` (the computer's reported tools: `name`, `title` = name, `description`, `read_only`) when connected, else empty.

### POST /connectors/{id}/connect  (local entry)
Marks it enabled (sealed `mcp_local`) and returns at once. `202 { "setup": true }`. `409 { "error": "unsupported" }` when the online computer reports `unsupported`. Works while the computer is offline (it sets up when it is next active). Idempotent.

### DELETE /connectors/{id}  (local entry)
Removes it from the enabled set; `204`. The computer stops the helper at its next heartbeat. Nothing else is removed.

### GET /connectors/tools
Adds the tools of enabled local entries whose host is online and entry `connected`, each with `"local": true`. New top-level array (always present, may be empty):
```json
"unavailable": [ { "connector": "blender", "connector_name": "Blender", "reason": "computer_offline" } ]
```
`reason` ∈ `computer_offline | app_closed | setup`. Listed for every enabled local entry that contributes no tools.

### POST /connectors/{id}/call  (local entry)
Same request and response as 029, plus optional `image_b64` (JPEG, ≤ 1280 px) in the 200 body: `{ "text": "…", "is_error": false, "image_b64": null }`. The server creates a job, waits up to 100 s for the result (`Timeout::none()` route, own limit), deletes the job row, returns it.
New errors: `409 computer_offline`, `409 app_closed`, `409 not_enabled`, `409 setup_incomplete`; existing `504 timeout`, `422 unknown_tool`, `404 not_found` apply. The job is marked abandoned if the wait ends first; a late result is dropped.

## New routes (computer only)
All need the bearer session; the computer also sends header `X-Sora-Host: h_<16 hex>`. They are mounted outside the subscription gate that blocks chat (a lapsed account's computer still reports), but a call still requires the normal session.

### PUT /local/host
Body: Report (data-model.md), limit 512 KiB. Upserts `local_hosts`, `seen_at = now`. Throttle 12 per minute per account.
`200 { "enabled": ["blender"] }` (the account's enabled set) so the computer reconciles without extra requests.

### GET /local/jobs/next?wait=25
Long-poll (`Timeout::none()`, server caps `wait` at 25 s, polls the table every 500 ms). Atomically claims the oldest queued job of this host (`UPDATE … WHERE id = (SELECT … FOR UPDATE SKIP LOCKED) RETURNING`). Also bumps `seen_at`.
`200 { "id": "…", "entry": "blender", "tool": "…", "args": {…} }` or `204` when none. Throttle 60 per minute.

### POST /local/jobs/{id}/result
Body `{ "text": "…", "is_error": false, "image_b64": null, "code": null }`, limit 1.5 MiB. Only the host that claimed the job. `204`; `404` unknown or already done; `409` not claimed by this host.

## Activity codes
Reuses 029 `activity.connector.read|write` with the display name ("Membaca Blender…", "Mengubah Blender…").

## Errors core turns into model text (core, Indonesian)
`computer_offline` → "komputer pengguna tidak aktif; minta pengguna membuka Sora di komputernya"; `app_closed` → "aplikasinya tidak bisa dibuka otomatis; minta pengguna membukanya"; `setup_incomplete`/`not_enabled` → "belum selesai disiapkan di Integrasi".
