# Data Model

## Plan (core, in memory; persisted as a ```plan block in the reply text)

| Field | Type | Notes |
|-------|------|-------|
| id | string | random, unique per conversation |
| tool | `sheets`/`docs`/`drive`/`gmail`/`calendar` | the integration |
| kind | string | plain Indonesian, e.g. "Saran pengeditan pada spreadsheet" |
| file | `{name, url}`? | absent for Gmail (recipient shown in steps) |
| steps | string[] | 1..20 numbered lines shown to the owner |
| calls | `{name, args}`[] | the exact write-tool calls; never shown, never sent to the app |

State (derived, never stored as a field): `waiting` → `confirmed` (answer ok) | `cancelled` (answer no) | `expired` (any other user turn, or a new plan). Only `waiting` accepts an answer; an answer is consumed once (FR-005).

Validation: every `calls[].name` is a write tool of `tool` and is installed; steps non-empty; at most 20 calls.

## Plan answer (app → core)

`{plan: id, ok: bool}`. Stored as the user turn `[[plan:<id>:ok]]` / `[[plan:<id>:no]]`.

## File card (```file block, core → app)

| Field | Type |
|-------|------|
| tool | `sheets` |
| id | spreadsheet id |
| name | file name |
| url | link |
| tab | tab title to open (optional) |
| summary | string[] (what changed) |

## Known file (server, inside the sealed grant's `files` map)

Existing `FileRecord` keyed by Google id, plus `origin: "sora" | "link"` and `used_at`. `origin` defaults to `sora` for records already stored.

## Check (core, after a confirmed plan)

Per write op: `range`, `planned` (rows of the plan's values), `stored` (what Google keeps: formulas as text), `shown` (formatted values). Derived: `matches` (cells equal after normalising: formula exact, number numeric, text trimmed), `different` (cell, planned, stored), `errors` (cell, shown error such as `#REF!`; an IMPORTRANGE cell with `#REF!` = needs access). Per tab op: tab present in the tab list read after the run. Never persisted: it becomes the reply's summary lines and the file card `summary`.

## Sheet grid (server → app)

`{name, url, tabs:[{id,title,index}], tab, frozen:{rows,cols}, rows:[[{v, f?, b?, bg?}]]}`: `v` formatted value, `f` formula, `b` bold, `bg` `#rrggbb`.
