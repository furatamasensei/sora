# Data Model: Integrations Marketplace

Server entities live in the sorarin repository; the app and core only ever see what the HTTP contract exposes.

## Tool (static catalogue)

| Field | Type | Notes |
|---|---|---|
| `id` | string | one of `calendar`, `sheets`, `docs`, `drive`, `gmail` (contract/UI contract) |
| `scope` | string | D2 in research.md: `calendar.events`, `drive.file`, `gmail.send` |
| `name`, `icon`, `description`, `can`, `never` | localized text | app-side, from ARB keys `integrations<Tool>*`; `can`/`never` are the detail page's two lists |

Validation: the id is the only thing the API accepts; unknown id → 404 `integration_unknown`.

## Grant (per account, server, sealed)

| Field | Type | Notes |
|---|---|---|
| `account` | string | the Google account email the grant belongs to; shown to the owner |
| `refresh_token` | string | sealed (AES-256-GCM), never sent to a device (FR-020) |
| `scopes` | string[] | union of the scopes of installed tools |
| `installed` | string[] | installed tool ids (subset of Tool.id) |
| `installed_at` | map id → unix seconds | per tool; null when not installed |
| `drive_folder` | string? | id of the "Sora" folder in that account's Drive, created once |
| `health` | `ok` / `reconnect` | broken when a refresh returns `invalid_grant` (D9) |

Rules: installing merges a scope and inserts an id, keeping the others; uninstalling removes only that id; when
`installed` becomes empty the grant is revoked at Google and deleted; a broken grant keeps its ids (so Calendar writes
stay queued) until a reconnect replaces the token.

Pre-feature row (`GoogleToken`) is read as
`{installed: ["calendar"], health: "ok", account: <google email>, scopes: ["calendar.events"]}` (D3).

## Sora file (per account, server)

| Field | Type | Notes |
|---|---|---|
| `id` | string | the Google file id |
| `tool` | string | `sheets` / `docs` / `drive` |
| `name` | string | the file's title/name |
| `url` | string | link the reply shows (FR-015) |
| `created_at` | unix seconds | for "the spreadsheet I made yesterday" |

Rules: created only inside the Sora folder; listing/reading/writing an id not in this table → 404
`integration_file_unknown` (only Sora's own files).

## Installed tool as the app and core see it (`GET /integrations`)

| Field | Type | Notes |
|---|---|---|
| `id` | string | all five always listed |
| `installed` | bool | |
| `health` | `ok` / `reconnect` | `reconnect` only meaningful when installed |
| `account` | string? | Google account of the grant; null when nothing is installed |
| `installed_at` | unix seconds? | null when not installed |

App model: `IntegrationTool(id, installed, health, account, installedAt)`; derived `state` = not installed / installed /
needs reconnect. No local persistence.

## Agenda event (existing, 007-agenda)

Keeps its id, title, start/end, location, description, `gcal_id` (the mirrored Google event) and the Google
`updated` stamp; the server uses those two to avoid duplicates, to let the newest edit win, and to not resurrect a
delete. No device-side change.

## Draft (in-process, core)

`gmail_draft` produces `{to, subject, body, draft}` where `draft = H(secret || to || subject || body)`; nothing is
stored. `gmail_send` requires the same fields plus `draft` and `confirmed: true` (D5).

## State transitions

```text
not installed --install(code)--> installed/ok --refresh invalid_grant--> installed/reconnect
installed/ok --uninstall--> not installed        installed/reconnect --reconnect(code)--> installed/ok
installed (last one) --uninstall--> grant revoked at Google, grant deleted
```
