# Contract: Sorarin server HTTP API (integrations)

Session auth as today (`Authorization: Bearer <session token>`). Every error is `json_error(status, code, english)`:
`{"error": "<english>", "code": "<code>"}`. The app never shows that English; it maps the response through
`userError`. Implemented in the sorarin repository by the parallel market-server worker; the app and core code here
consume it.

## Tools list

`GET /integrations` → 200

```json
{"tools": [
  {"id": "calendar", "installed": true, "health": "ok", "account": "x@gmail.com", "installed_at": 1733100000},
  {"id": "sheets", "installed": false, "health": "ok", "account": null, "installed_at": null},
  {"id": "docs", "installed": false, "health": "ok", "account": null, "installed_at": null},
  {"id": "drive", "installed": false, "health": "ok", "account": null, "installed_at": null},
  {"id": "gmail", "installed": false, "health": "ok", "account": null, "installed_at": null}
]}
```

Always all five ids, in this order. `health` is `"ok"` or `"reconnect"`; `account` is the Google account of the grant
when at least one tool is installed, else null.

## Install / uninstall

`POST /integrations/{id}/install` — phone session only

Request `{"code": "<server auth code for that tool's scope>"}`; response 200 = the tool object of `GET /integrations`.

| status | code | when |
|---|---|---|
| 400 | `integration_scope_missing` | the traded token does not carry the tool's scope |
| 400 | `integration_code_invalid` | Google refused the code |
| 404 | `integration_unknown` | id is not one of the five |
| 409 | `integration_phone_only` | called from a non-phone session |

Trades the code, merges the scope into the account's grant, adds the id, keeps every other installed tool, and restores
`health: "ok"` when this is a reconnect.

`DELETE /integrations/{id}` → 200 `{"ok": true}`. Removes the tool at once; when no installed tool remains it revokes
the grant at Google (`POST https://oauth2.googleapis.com/revoke`) and deletes it. Sorarin's own data is kept. Unknown id
→ 404 `integration_unknown`.

## Health and refusals on tool calls

- A refresh failing with `invalid_grant` marks the grant broken: every installed tool reports `"health":"reconnect"`
  until a new install/reconnect succeeds.
- Any tool route for a broken grant → 409 `integration_needs_reconnect`.
- Any tool route for a tool that is not installed → 409 `integration_not_installed`.
- Reading/writing a Google file id that is not a Sora file → 404 `integration_file_unknown`.

## Back-compat (pre-feature Calendar)

- `POST /calendar/connect` `{"code"}` = install `calendar`.
- `GET /calendar/status` → `{"connected": bool}` = `calendar` installed && `health == "ok"`.
- Existing `GoogleToken` rows count as an installed, healthy `calendar` with scope `calendar.events` (read-time
  fallback, research D3).

## Calendar sync offer

`GET /integrations/calendar/sync-offer` → `{"local_only": 3}`: agenda events never pushed to Google (0 when Calendar is
not installed).

`POST /agenda/sync` (existing) → `{"sent": n, "received": m}` plus the existing keys
(`events`, `notes_updated`, `synced_at`). Push only goes to Google when `calendar` is installed and healthy; failed
pushes stay queued and are sent after a reconnect. A pull never overwrites a local edit newer than Google's `updated`,
and a locally deleted event is not resurrected.

## Sheets

`POST /integrations/sheets` `{"title": "Pengeluaran", "rows": [["a", "b"]]}` → `{"id", "name", "url"}`
`POST /integrations/sheets/{id}/rows` `{"rows": [["c"]]}` → `{"id", "name", "url"}`
`GET /integrations/sheets/{id}` → `{"name", "url", "rows": [["a", "b"], ["c"]]}`

## Docs

`POST /integrations/docs` `{"title": "Notulen", "text": "..."}` → `{"id", "name", "url"}`
`POST /integrations/docs/{id}/text` `{"text": "..."}` → `{"id", "name", "url"}` (appends)
`GET /integrations/docs/{id}` → `{"name", "url", "text"}`

## Drive

`POST /integrations/drive` `{"attachment": "<attachment id>", "name": "foto.jpg"}` → `{"id", "name", "url"}`
(it copies an attachment already uploaded to Sorarin/R2 into the Sora folder)
`GET /integrations/drive` → `{"files": [{"id", "name", "url", "tool", "created_at"}]}` — every Sora file (sheets, docs,
drive)

## Gmail

`POST /integrations/gmail/send` `{"to": ["a@b.c"], "subject": "...", "body": "..."}` → `{"id": "<message id>"}`.
The confirmation step lives in the core tool (`gmail_draft` → `gmail_send`), never on this route alone: the route only
sends what it is given.
