# Data Model: Medication Reminder

Document `meds` (sealed, one per account): `{ <id>: Medicine, "_prefs": Prefs }`.

## Medicine
| Field | Type | Rule |
|-------|------|------|
| name | string | 1..80 chars |
| amount | number | > 0; tablet/kapsul: multiple of 0.25 |
| unit | string | tablet, kapsul, ml, sendok, tetes |
| slots | [{part, time}] | 1..4; part ∈ pagi, siang, sore, malam, unique; time `HH:MM` |
| start | `YYYY-MM-DD` | required |
| end | `YYYY-MM-DD` | ≥ start; absent = ongoing |
| total | number? | amount on hand the duration was worked out from |
| taken | {`YYYY-MM-DD/part`: `HH:MM`} | only for days in start..end and existing parts |
| gcal | {part: event id}? | server-only, set when pushed to Google |
| updated | int | unix seconds |

## Prefs (`_prefs`)
| Field | Type | Default |
|-------|------|---------|
| remind | bool | true |
| gcal | bool | false |

## Derived (not stored)
- **Dose**: (medicine id, date, part, time) for each date in start..end and each slot.
- **Day mark** (app strip): `done` if the day has ≥ 1 dose and all are taken; `missed` if the day is before today and any dose is untaken; else none.
- **Snooze** (device only, prefs): `{ "<id>/<date>/<part>": until }`.

## Transitions
- Dose: open → taken (Sora `take`, page check, notification action) → open (page uncheck / `untake`).
- Medicine edit: future taken records kept for parts that still exist; past records never change; delete removes the medicine and its Google events.
