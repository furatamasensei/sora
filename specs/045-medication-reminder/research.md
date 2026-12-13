# Research: Medication Reminder

## R1 Storage
- Decision: new sealed account document `meds` (own table, like `finance`, `agenda`).
- Rationale: `accounts::load/save/merge` already seal per account; one table per kind is the existing rule (`actions/records.rs`).
- Alternatives: inside `agenda` (mixes sync metadata and health data, would push to Google by default); inside `notes` lists (no dose slots or taken times).

## R2 Where dose logic lives
- Decision: server tool `meds` owns add/take/status/duration; app has only pure day-status and notification planning.
- Rationale: constitution IV; phone, desktop and web all talk to the same tool.
- Alternatives: app-side engine logic (would need copies per platform).

## R3 "Through the Agenda"
- Decision: doses are derived entries — shown in the Agenda daily list and in `calendar list` — not stored as agenda events.
- Rationale: one source of truth; editing a medicine updates every day at once; no hundreds of events.
- Alternatives: one agenda event per dose (duplicate data, sync storms, deletion drift).

## R4 Google Calendar
- Decision: when `_prefs.gcal` is on, one daily recurring event (`RRULE:FREQ=DAILY;UNTIL=end`) per medicine slot, ids kept on the medicine; off deletes them.
- Rationale: few events, follows `actions/agenda.rs` push helpers; default off (owner's answer).
- Alternatives: per-dose events (hundreds).

## R5 Notifications and repeats
- Decision: Android local notifications planned by a pure function: per untaken dose in the next 48 h, alerts at time, +15, … +120 min (9). Notification actions "Sudah diminum" (PUT /meds taken) and "Tunda 15 menit" (local snooze: cancel that dose's alerts until now+15, then resume the remaining window). Off when `_prefs.remind` is false.
- Rationale: same plugin and pattern as `DebtReminders`/`TodoReminders`; 48 h keeps under Android's 500 pending limit.
- Alternatives: server push (no push channel for this today); Sora speaking unprompted (mic/speaker not always on).

## R6 "Which one?"
- Decision: `take` without a name: open doses today grouped by medicine; one medicine → mark its earliest open slot; several → reply `matches` so Sora asks. With a name → that medicine's earliest open slot today.
- Rationale: matches the debts `find` pattern that the model already handles well.

## R7 Duration from amount on hand
- Decision: `days = floor(total / (amount × slots))`, leftover reported; end = start + days − 1.
- Rationale: owner's answer; same unit required.

## R8 Units
- Decision: unit ∈ {tablet, kapsul, ml, sendok, tetes}; tablet/kapsul amounts in quarters (0.25 steps); ml/sendok/tetes positive numbers.
