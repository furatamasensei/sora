# Contract: model-facing tools (core/src/integrations.rs)

Offered only when the tool is installed (`GET /integrations`); each result is a JSON text the model reads. Results
carry `name` and `url` so the reply can link the file (FR-015). A refusal from the server is returned as
`ERROR: …` and the prompt tells the model to say it plainly.

| tool | parameters | server route |
|---|---|---|
| `sheets_create` | `title` string, `rows` array of arrays of strings | `POST /integrations/sheets` |
| `sheets_append` | `id` string, `rows` array of arrays | `POST /integrations/sheets/{id}/rows` |
| `sheets_read` | `id` string | `GET /integrations/sheets/{id}` |
| `docs_create` | `title` string, `text` string | `POST /integrations/docs` |
| `docs_append` | `id` string, `text` string | `POST /integrations/docs/{id}/text` |
| `docs_read` | `id` string | `GET /integrations/docs/{id}` |
| `drive_save` | `list`, `item`, optional `sub`, optional `lampiran`, optional `name` | `POST /integrations/drive` |
| `drive_list` | none | `GET /integrations/drive` |
| `gmail_draft` | `to` array of strings, `subject` string, `body` string | none (sends nothing) |
| `gmail_send` | `to`, `subject`, `body`, `draft`, `confirmed` (must be `true`) | `POST /integrations/gmail/send` |

## Gating

`tools::specs` adds a tool only when its id is in the installed list the `Agent` fetched (`calendar` →
`kalender` already exists separately and is never replaced; its Google write is a server decision). `gmail` adds both
`gmail_draft` and `gmail_send`.

## Prompt line

When signed in the prompt names installed tools and the not-installed ones, so asking for an uninstalled ability gets
a plain "belum dipasang, pasang di Integrasi" instead of an attempt (FR-011).

## Gmail confirmation

`gmail_draft` returns `{to, subject, body, draft}`; `draft` is a keyed hash of the three fields. `gmail_send`
recomputes it and refuses with `ERROR: …` when the draft does not match, so a send is reachable only after a draft in
this app process; `confirmed: true` is set by the model only after the owner said yes in that conversation (FR-016).

## Drive attachment

`drive_save` names an attachment already on the server (a to-do item's attachment), resolves its id through the existing
notes sync, and asks the server to copy it into the Sora folder. A chat file that was never uploaded cannot be saved
this version (the HTTP contract takes an attachment id).
