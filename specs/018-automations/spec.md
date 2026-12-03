# Feature Specification: Automations (Scheduled Sora Tasks)

**Feature Branch**: `018-automations`
**Created**: 2026-12-03
**Status**: Draft
**Input**: The owner writes a task once ("tiap jam 7 pagi ringkas agenda & to-do hari ini", "tiap Jumat jam 17
rekap pengeluaran minggu ini") and Sora runs it on the server on a schedule, even with every device off. Each run
is a server-side Sora turn with the account's model through the same OpenRouter path and quota metering as the proxy,
reading and writing the account's own stores (agenda, to-do, notes, finance) with a small safe tool set. The result
is saved as a new chat session (drawer, `sesi_lama`) and recorded in the run inbox. The app gets an Automations page
(drawer row under Integrasi): list with an enabled switch, next run, last result; create/edit sheet; delete; and
"Jalankan sekarang".

## Clarifications

### Session 2026-12-03 (owner asleep: every answer below is a recorded assumption)

- Q: Where does the schedule's timezone come from? → A: the device sends its UTC offset (the existing
  `X-Timezone-Offset` header, in seconds) and the server stores it with the automation; a fixed offset, no
  daylight-saving rules (Sora's users are in WIB/WITA/WIT).
- Q: Which model runs an automation? → A: the same model the phone uses (`anthropic/claude-haiku-5.5`), a server
  constant overridable with `AUTOMATION_MODEL`.
- Q: What happens with no active subscription or an empty quota? → A: the run is recorded as `skipped` with a plain
  reason and costs nothing; it is not retried later for that slot.
- Q: Which tool set? → A: read agenda, read to-do lists, read notes, read finance (with totals), add to-do, add note.
  No sending, no deleting, no Google calls: the owner is not present to confirm anything.
- Q: Where is the run inbox read by the app? → A: `GET /automations/runs`; the repository exposes it so the
  parallel notifications page can show it. This feature builds no notifications page.
- Q: A failed or skipped run: a chat session too? → A: no. Only an `ok` run writes a session; every run writes an
  inbox row with its status and a one-line summary (a skip/failure line is the summary).
- Q: Monthly on day 31 in a 30-day month? → A: the last day of that month (clamped), stated in the page's schedule
  summary as "tanggal 31".

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Write an automation once (Priority: P1)

The owner opens Automations from the drawer, taps "Otomasi baru", types a name ("Ringkasan pagi") and the prompt
("tiap jam 7 pagi ringkas agenda & to-do hari ini"), picks daily at 07:00 and saves. The list shows it enabled with
its next run.

**Why this priority**: without creating and storing an automation nothing else exists.

**Independent Test**: create one, reopen the app: the row is there with the same schedule and a next run in the
future.

**Acceptance Scenarios**:

1. **Given** the Automations page, **When** the owner saves a name, prompt and daily time, **Then** the row appears
   with that schedule, enabled, and a next run after now in the owner's time zone.
2. **Given** a saved automation, **When** the owner turns the switch off, **Then** it keeps its settings, shows no
   next run, and no scheduled run happens.
3. **Given** an account with 10 automations, **When** the owner tries to add another, **Then** the page says the
   limit is 10 and nothing is saved.

---

### User Story 2 - Sora runs it while every device is off (Priority: P1)

At the scheduled time the server runs the prompt as a Sora turn: it reads the account's agenda, to-do lists, notes
and finance with its small tool set, writes the summary, saves it as a new conversation titled with the
automation's name, and records the run. The owner opens Sora later and finds the conversation in the drawer.

**Why this priority**: the whole point is that it happens without the owner or a device.

**Independent Test**: schedule one for a minute ahead (or run it now), wait, then open the drawer: the conversation
is there with Sora's summary.

**Acceptance Scenarios**:

1. **Given** a due automation, **When** the server's tick fires, **Then** exactly one run happens for that slot, the
   conversation is saved as device "Automation" with the automation's name as title, and the run row says ok with the
   summary.
2. **Given** a run, **When** it finishes, **Then** its real OpenRouter cost is charged to the account's quota.
3. **Given** the same slot is seen again (a second tick, a restarted server), **Then** the automation does not run
   again for it.
4. **Given** a run still going after 2 minutes, **When** the limit is hit, **Then** it stops, the run row says failed
   with a plain line, and nothing is written to the conversations.

---

### User Story 3 - Quota or subscription runs out (Priority: P2)

An automation comes due while the account has no active subscription or its monthly quota is used up. Nothing is
sent to the model; the run row says skipped with "Kuota Sora bulan ini sudah habis." (or the subscription line) and
the next slot is scheduled as usual.

**Independent Test**: put the account's usage at the quota, run an automation now: the run row says skipped and no
conversation appears.

**Acceptance Scenarios**:

1. **Given** usage at or above the quota, **When** an automation runs, **Then** no AI call is made, the run is
   `skipped`, and nothing is charged.
2. **Given** a lapsed subscription, **When** an automation runs, **Then** the run is `skipped` with the
   subscription line.

---

### User Story 4 - Run now, and keep the list tidy (Priority: P2)

The owner taps "Jalankan sekarang" on a row to try it without waiting, edits an automation's prompt or schedule, and
deletes one after confirming.

**Acceptance Scenarios**:

1. **Given** a row, **When** the owner taps "Jalankan sekarang", **Then** a run starts on the server and the row's
   last result updates after the next load.
2. **Given** a row, **When** the owner deletes it and confirms, **Then** it disappears and never runs again.
3. **Given** the page opened offline with a cached list, **When** it draws, **Then** the rows are there at once with
   no loading spinner.

### Edge Cases

- The owner changes the schedule: the next run is recomputed from now, never from the old schedule.
- The owner edits a prompt while a run is in flight: the in-flight run keeps the prompt it started with.
- A run fails because the provider is down: the row says failed plainly, the quota is charged only for calls that
  returned a cost, and the next slot runs normally.
- An automation prompt asks Sora to send an email or delete data: the tool set has nothing for that; Sora says it
  cannot do it in a scheduled run.
- Monthly on day 29-31 in a shorter month: runs on that month's last day.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: An automation MUST have a name (1-80 chars), a prompt (1-2000 chars), a schedule, a time zone offset
  and an enabled flag.
- **FR-002**: A schedule MUST be one of: daily at HH:MM; weekly on one or more weekdays at HH:MM; monthly on a day
  1-31 at HH:MM.
- **FR-003**: The server MUST compute the next run in the owner's time zone and store it with the automation.
- **FR-004**: The server MUST run a due automation with no device involved, at most once per scheduled slot, and stop
  a run after 2 minutes.
- **FR-005**: A run MUST use the account's model through the same OpenRouter endpoint and metering as the AI proxy,
  charging the reply's real `usage.cost` to the account's quota.
- **FR-006**: A run MUST be skipped, with no AI call, when the subscription is inactive or the quota is used up; the
  run row MUST say so plainly.
- **FR-007**: A scheduled run's tool set MUST be: read agenda, read to-do lists, read notes, read finance (entries
  and totals), add a to-do, add a note. Nothing that sends, deletes or touches Google.
- **FR-008**: An `ok` run MUST be saved as a new conversation in `/sessions`: device "Automation", title = the
  automation's name, one user turn with the prompt and one assistant turn with the summary.
- **FR-009**: Every run MUST be recorded in the run inbox: automation id, name, time, status (ok/failed/skipped) and
  a summary.
- **FR-010**: An account MUST hold at most 10 automations.
- **FR-011**: The app MUST list automations with an enabled switch, the schedule in words, the next run and the last
  result; create and edit them in a sheet; delete with confirmation; and start a run now.
- **FR-012**: The app MUST open the page from the cached list at once (no loading spinner) and refresh in the
  background.
- **FR-013**: All new text MUST exist in the four app languages (`en`, `id`, `ja`, `pt`).
- **FR-014**: The app MUST expose the run inbox through its repository for the notifications page built in parallel;
  this feature MUST NOT build that page.

### Key Entities

- **Automation**: id, account, name, prompt, schedule kind, minute of day, days (weekdays or day of month), zone
  offset, enabled, next run, last run/status/summary.
- **Automation run**: id, automation, account, slot, time, status, summary.

## Success Criteria *(mandatory)*

- **SC-001**: An owner can create a daily automation in under a minute and sees it in the list with the correct next
  run.
- **SC-002**: A due automation runs and its conversation appears in the drawer with no device online.
- **SC-003**: No slot ever produces two runs.
- **SC-004**: A run's charge equals the model's reported cost for that run.
- **SC-005**: The Automations page draws from cache on the first frame, offline included.
