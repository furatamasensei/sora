# Data Model: Automations

## Table `automations`

| Column | Type | Notes |
| --- | --- | --- |
| `id` | text PK | `a-` + 16 hex chars |
| `sub` | text | the account |
| `name` | text | 1-80 chars, the conversation's title |
| `prompt` | text | 1-2000 chars, the user turn |
| `kind` | text | `daily` \| `weekly` \| `monthly` |
| `minute` | int | minutes from local midnight, 0-1439 |
| `days` | text | `weekly`: `0`-`6` comma list (0 = Sunday); `monthly`: one day `1`-`31`; `daily`: `` |
| `tz_offset` | int | seconds east of UTC, as `X-Timezone-Offset` sends it |
| `enabled` | boolean | off = no next run, never picked |
| `next_run` | bigint | Unix seconds of the next slot (0 when disabled) |
| `last_run` | bigint? | Unix seconds of the last finished run |
| `last_status` | text? | `ok` \| `failed` \| `skipped` |
| `last_summary` | text? | one line for the list |
| `updated_at` | bigint | Unix seconds |

Indexes: `automations_sub` on `(sub)`; `automations_due` on `(next_run)` where `enabled`.

## Table `automation_runs` (the run inbox)

| Column | Type | Notes |
| --- | --- | --- |
| `id` | text PK | `r-` + 16 hex chars |
| `automation_id` | text | |
| `sub` | text | the account |
| `slot` | bigint | the scheduled time (or the trigger time for a run now) |
| `at` | bigint | when it ran |
| `status` | text | `ok` \| `failed` \| `skipped` |
| `summary` | text | Sora's summary, or the plain reason it did not run |

Unique `(automation_id, slot)`; index `automation_runs_sub` on `(sub, at DESC)`.

## Derived values

- **Next run**: from `kind`, `minute`, `days` and `tz_offset`, strictly after now; monthly days past the month's
  length clamp to its last day.
- **Schedule in words**: the app builds it from the same fields ("Setiap hari 07.00", "Setiap Jumat 17.00",
  "Tanggal 1 setiap bulan 08.00") so the server sends no prose.
- **Conversation**: written into `/sessions` as
  `{"auto-<hex>": {"started", "updated", "device": "Automation", "title", "turns": [user, assistant]}}`; the
  document keeps its 50 most recently active talks.
