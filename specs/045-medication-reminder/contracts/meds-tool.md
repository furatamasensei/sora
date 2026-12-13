# Contract: Sora tool `meds`

Parameters: `action` ∈ add, update, delete, take, untake, status, list; `id`, `name`, `amount`, `unit`,
`slots` [{part, time}], `days`, `total`, `start`, `date`, `part`, `time`.

| Action | Needs | Result |
|--------|-------|--------|
| add | name, amount, unit, slots with times, and days or total | saved medicine with `start`, `end`, `days`, `leftover`; missing field → `{"missing": [...]}` so Sora asks only that |
| update | id or name + fields | updated medicine |
| delete | id or name | removed |
| take | optional name/part/time (default now) | one open dose → marked `{name, part, date, time}`; several medicines open → `{"matches": [...], "note": "ask which"}`; none open → `{"all_taken": true}` |
| untake | name/id + part, date | record removed |
| status | optional date (default today) | `{date, taken: [{name, part, time}], open: [{name, part, time}]}` |
| list | — | medicines with today's doses |

Several medicines share a name → `matches` with part/amount to tell them apart.
