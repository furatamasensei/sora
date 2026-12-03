# Core ↔ app contract

## New core tools
- `sheets_open(url)` → read; `{id, name, url, tabs}`.
- `sheets_tabs(id)` / `sheets_read(id, tab?)` → read.
- `rencana(tool, kind, file?, steps[], calls[])` → shows a plan, returns `"rencana ditampilkan, tunggu jawaban pengguna"` and ends the turn.
- Write tools (`sheets_create`, `sheets_append`, `sheets_batch`, `docs_create`, `docs_append`, `drive_save`, `gmail_send`, Calendar writes when the Calendar integration is installed) are listed to the model only as valid `calls[].name` inside `rencana`, never callable directly. `gmail_draft` and the `draft`/`confirmed` arguments go away.

## Activity codes (Event::Status → hub → ChatEvent kind `activity`)
`activity.integration.<tool>.<phase>` with optional `|<file name>`; `phase` ∈ `connecting`, `reading`, `working`, `finishing`. Both hubs forward every `activity.*` Status; `Event::Tool` no longer sets activity.

## Reply blocks (inside the reply text, after the prose)
- ```` ```plan {"id","tool","kind","file":{"name","url"}?,"steps":[...]} ```` (no `calls`)
- ```` ```file {"tool","id","name","url","tab"?,"summary":[...]} ````

## Plan answer (app → hub → core)
The card sends the owner's message `[[plan:<id>:ok]]` / `[[plan:<id>:no]]` through the existing chat send (no new signal: both hubs pass typed text to `Agent::ask` already). Core recognizes the whole-message marker: if the plan is `waiting`, records the user turn starting with that marker; ok runs `calls` in order (phase `working`), then the model writes the summary; no adds a one-line acknowledgement. Otherwise it answers that the plan no longer applies and changes nothing (already answered, expired, another device's card).

## Voice
While a plan is `waiting`, the next utterance "ya", "oke", "konfirmasi", "lanjut" confirms; "batal", "jangan", "nggak" cancels; anything else expires the plan and is a normal turn.
