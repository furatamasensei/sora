# Research: Automations

## R1. What ticks the schedule, with no cron in production

`laravel-rust` offers two primitives: the scheduler (`schedule:run` from cron) and ticks (`with_ticks`, every N
seconds inside `serve` and every queue worker). The container runs only the binary: it migrates, spawns
`queue:work`, then serves. There is no cron entry to add, so a `#[schedule::tasks]` entry would never fire.
**Decision**: a tick every 30 s, named `automations`, restricted to `host.is_server()`, that only finds due
automations and dispatches one queued job each. The tick stays fast; a slow run never delays the next tick.
Tests run the same function with `app.tick("automations")`.

## R2. Exactly one run per slot

Two servers, two workers, a restart mid-tick: the claim must be one atomic statement. The automation's `next_run`
is advanced in the same `UPDATE ... WHERE id = $1 AND next_run = $2 RETURNING *` that selects it, so only the
statement that still sees the old slot gets a row back. The run inbox row is keyed `(automation_id, slot)` and
written with `ON CONFLICT DO UPDATE`, so a retried write cannot duplicate it.

## R3. Cost and quota

The proxy charges `usage.cost` from OpenRouter's reply. An automation makes the same call (non-streamed, with
`usage: {include: true}`) and charges each reply's `usage.cost` right after it returns, so a run killed by the
2-minute limit still pays for the calls that did return. The access check mirrors `proxy::forward`:
`play::access` + `records::usage_get` against `sorarin.quota_usd()`.

## R4. Time zones without a tz database

The devices already send `X-Timezone-Offset` (seconds east of UTC) with every write. Storing that offset means
schedule math is plain arithmetic: a civil-date conversion from Unix seconds plus a fixed offset. No `chrono-tz`
dependency, no DST rules (the app has no WIB/WITA/WIT DST); the trade-off is documented in the spec.

## R5. Where the run's words live

`/sessions` holds `{id: {started, updated, device, title, turns: [{role, text}]}}`, sealed per account.
`sesi_lama` reads any turn by role, so an automation's conversation is readable by asking "tadi kamu bilang apa?".
The server prunes the document to the 50 most recently active talks on write, like the core does.

## R6. Tool set and its data

The server already owns every store: `accounts::load(kind, sub)` returns the sealed JSON document.

| Tool | Reads/writes | Source |
| --- | --- | --- |
| `baca_agenda` | read events in the next N days | `/agenda` (`{id: {title, start, end, all_day, location}}`) |
| `baca_todo` | read the lists | `/notes` (`{list: [items]}`) |
| `baca_catatan` | read the notes | `/memos` (`{id: {title, body}}`) |
| `baca_keuangan` | read entries + totals for a date range | `/finance` (`{id: entry}`) |
| `tambah_todo` | append one item to a list | `/notes` |
| `tambah_catatan` | add one note | `/memos` |

Totals are summed on the server, never by the model (the constitution's numbers rule). Google is out of scope: an
unattended turn cannot confirm a write, and reading Google adds latency and failure modes for no MVP value.

## R7. 2-minute limit

`laravel::task::timeout(2.minutes(), run(...))` in the job. A cancelled run leaves the conversation unwritten and
the inbox row `failed` with "Waktunya habis."; the calls that already returned were charged as they happened.
