# Contract: Automations API (server `/automations`)

Every route sits behind `app_caller` + `app_subscription` like the rest of the account's data. Bodies are JSON;
errors use the uniform `{"error", "code"}` shape. Times are Unix seconds; schedules are the account's local time
via `tz_offset`.

## `GET /automations`

```json
{ "automations": [ {
  "id": "a-1f2e3d4c5b6a7980",
  "name": "Ringkasan pagi",
  "prompt": "tiap jam 7 pagi ringkas agenda & to-do hari ini",
  "kind": "daily",
  "minute": 420,
  "days": [],
  "tz_offset": 25200,
  "enabled": true,
  "next_run": 1796348400,
  "last_run": 1796262000,
  "last_status": "ok",
  "last_summary": "Hari ini ada 2 acara dan 3 to-do."
} ] }
```

## `POST /automations` (create), `PUT /automations/{id}` (replace)

Body (create needs every field; update takes the same full body):

```json
{ "name": "Ringkasan pagi", "prompt": "…", "kind": "daily", "minute": 420, "days": [], "tz_offset": 25200,
  "enabled": true }
```

- 200 with the automation object (as above) on success.
- 400 `invalid_automation` when a field is out of range, the body is not an object, or `days` does not match
  `kind` (weekly: 1-7 unique values in 0-6; monthly: exactly one in 1-31; daily: empty).
- 404 `automation_not_found` (update/delete) when the id is not this account's.
- 409 `automation_limit` on create when the account already holds 10.

## `DELETE /automations/{id}`

204 on success; 404 `automation_not_found` otherwise. The run inbox keeps its rows.

## `POST /automations/{id}/run`

202 `{"queued": true}` — the run happens in the queue (no AI on the request thread). 404 `automation_not_found`
otherwise. An inactive subscription or an empty quota turns the run into a `skipped` inbox row, not an HTTP error.

## `GET /automations/runs`

```json
{ "runs": [ {
  "id": "r-00112233445566aa",
  "automation_id": "a-1f2e3d4c5b6a7980",
  "name": "Ringkasan pagi",
  "at": 1796262000,
  "status": "ok",
  "summary": "Hari ini ada 2 acara dan 3 to-do."
} ] }
```

Newest first, the account's last 20 runs.

# Contract: Scheduled turn

`POST {OPENROUTER_API_URL}/chat/completions` (or `{UPSTREAM_BASE}/openrouter/chat/completions`) with the server's
`OPENROUTER_API_KEY`, non-streamed:

```json
{ "model": "anthropic/claude-haiku-5.5", "messages": [ {"role": "system", "content": "…"}, {"role": "user",
"content": "<the automation prompt>"} ], "tools": […six tools…], "usage": {"include": true}, "max_tokens": 700 }
```

Each reply's `usage.cost` is charged to the account's quota. At most 6 steps (a tool call and its result count as
one); the last assistant text becomes the run's summary and the conversation's assistant turn.
