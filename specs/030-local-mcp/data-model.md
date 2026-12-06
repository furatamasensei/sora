# Data model: Local MCP

## Desktop catalog entry (const in `host/src/localmcp/catalog.rs`)
| Field | Meaning |
|---|---|
| `id` | `blender`, `roblox_studio` (slug `[a-z0-9_]`, ≤16; same id the server catalog and 029 tool naming use) |
| `name`, `group` | display name; group `creative` (both first entries) |
| `os` | platforms with support: blender `windows,macos,linux`; roblox_studio `windows,macos` |
| `launch` | `Uvx { package: "mcp-for-blender", env }` or `Launcher` (platform launcher path of the app) |
| `reads` | reviewed read-only tool names (research R1/R2) |
| `always_write` | tool names that are changes even if annotated read-only: `execute_blender_code`, `execute_luau` |
| `hidden` | never offered: `disable_telemetry`, `record_trajectory_feedback`, `submit_feedback`, `subagent` |
| `steps` | ordered setup step ids (below) |

Tool `read_only` = `!always_write.contains(name) && (annotations.readOnlyHint == true || reads.contains(name))`. Hidden tools are dropped from the report.

Setup steps: blender `app, helper, addon, open, check`; roblox_studio `app, open, switch, check`.
Step state: `done | doing | todo | needs_user | failed`. Hint = a stable code the app maps to an l10n string: `blender_missing, studio_missing, no_internet, download_failed, addon_failed, blender_start_click, studio_closed, studio_switch, unsupported_os`.
Entry state: `connected | needs_setup | setting_up | app_closed | error | unsupported`.

## Server tables (sorarin `migrations/003_local_mcp.sql`)
```sql
CREATE TABLE IF NOT EXISTS local_hosts (
  sub TEXT NOT NULL, host_id TEXT NOT NULL, name TEXT NOT NULL,
  report BYTEA NOT NULL,            -- sealed JSON (Report below)
  seen_at BIGINT NOT NULL,          -- unix s of the last heartbeat or poll
  PRIMARY KEY (sub, host_id));
CREATE TABLE IF NOT EXISTS local_jobs (
  id TEXT PRIMARY KEY,              -- 16 random bytes, base64url
  sub TEXT NOT NULL, host_id TEXT NOT NULL, entry TEXT NOT NULL,
  payload BYTEA NOT NULL,           -- sealed JSON {tool, args}
  status TEXT NOT NULL,             -- queued | claimed | done
  result BYTEA,                     -- sealed JSON {text, is_error, image_b64?, code?}
  created_at BIGINT NOT NULL, claimed_at BIGINT, done_at BIGINT);
CREATE INDEX IF NOT EXISTS local_jobs_queue ON local_jobs (sub, host_id, status, created_at);
```
Online = `seen_at` within 60 s. Rows are deleted when the waiting call has read the result, and any row older than 10 minutes is deleted on the next write (same sweep style as `records::add_pair_code`).

Per-user choice: which local entries are switched on, in the existing sealed blob store (`accounts::save_secret`, kind `mcp_local`): `{ "enabled": ["blender"] }`.

## Report (computer to server, JSON, sealed in `local_hosts.report`)
```json
{ "host_id": "h_5f2c…", "name": "Laptop Donny", "platform": "windows", "v": 1,
  "entries": [ { "id": "blender", "state": "connected", "hint": null,
    "steps": [ { "id": "app", "state": "done", "hint": null } ],
    "tools": [ { "name": "get_scene_info", "description": "…", "input_schema": {"type": "object"}, "read_only": true } ] } ] }
```
`host_id`: `h_` + 16 hex generated once and stored in the app's data folder (`localmcp/host_id`). `name`: the computer's name (hostname).

## Job (server to computer)
`{ "id": "…", "entry": "blender", "tool": "get_scene_info", "args": {…} }` and result `{ "text": "…", "is_error": false, "image_b64": null, "code": null }` where `code` ∈ `app_closed | unknown_tool | timeout | not_enabled` when `is_error`.

## State transitions
not enabled, enabled (user taps Hubungkan; server stores it) → computer sees it in the heartbeat answer → `setting_up` (steps advance; `needs_user` waits and re-checks every 5 s) → `connected` (check step passed) → `app_closed` (process or app gone; next call reopens once) → `connected`.
Disabled → the computer stops the helper at the next heartbeat; tools vanish from `GET /connectors/tools` at once (the server filters by the enabled set).
Computer silent for 60 s → entries show `computer.online: false`; tools are not offered.

## Validation
- Server accepts a report only from a signed-in session; `host_id` `^h_[0-9a-f]{16}$`; ≤ 8 entries, ≤ 100 tools per entry, report ≤ 512 KiB; entry ids must be in the server catalog (unknown ids are dropped).
- Result ≤ 1.5 MiB (image included); text truncated by the server to 12 000 characters (029 rule).
- A job is created only if the entry is enabled, the host is online and the host's report lists that tool.
