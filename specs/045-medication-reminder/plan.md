# Implementation Plan: Medication Reminder

**Branch**: `feat/045-medication-reminder` (sora) + `feat/045-medication-reminder` (sorarin) | **Date**: 2026-12-14 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `/specs/045-medication-reminder/spec.md`

## Summary

A new sealed per-account document `meds` on the Sorarin server holds the owner's medicines, their dose slots,
taken records and two settings (reminders on/off, send to Google Calendar on/off). Sora gets one server tool,
`meds`, that adds/updates/deletes medicines, records a dose taken (asking which one when several are open) and
answers whether a day's doses were taken. The app gets an **Obat** page that is the Agenda page with a different
list and a date strip that shows a green check / red mark; the shared Agenda layout is reused, not copied. Doses also
appear in the Agenda's daily list and in Sora's `calendar list`. Android local notifications remind at each dose time
and every 15 minutes for 2 hours while untaken, with "Sudah diminum" and "Tunda 15 menit" actions. Google Calendar
gets one daily recurring event per dose slot, only when the owner turns that on.

## Technical Context

**Language/Version**: Rust (edition 2024, sorarin server), Dart 3 / Flutter (sora app)

**Primary Dependencies**: existing only — `laravel` framework crate, `serde_json` (server); `flutter_bloc`,
`flutter_local_notifications`, `timezone`, `go_router`, `material_ui` (app). No new dependency.

**Storage**: new sealed Postgres table `meds` (one blob per account), same pattern as `finance`/`agenda`;
app caches it in prefs like the other repositories.

**Testing**: `cargo test -p server meds` (unit tests in the tool module and the validator); `flutter test` on the new
pure planners and the page.

**Target Platform**: Android phone (notifications), Windows/macOS desktop and web (page + Sora, no notifications).

**Project Type**: mobile/desktop app + API server (two repos).

**Performance Goals**: Obat page opens from cache instantly; a Sora `meds` call is one document load + one save.

**Constraints**: Android keeps ≤ 500 pending alarms per app → schedule only the next 48 h of doses (≤ 9 alerts per
dose); the rest is rescheduled on every load/change, as the debt and to-do reminders do.

**Scale/Scope**: a handful of medicines per owner; taken records ~4 per day per medicine.

## Constitution Check

| Principle | Status |
|-----------|--------|
| I. Evidence | Plan rests on read code: `debts` tool + `finance` doc pattern, `DebtReminders`/`TodoReminders` scheduling, `CalendarGrid`, `soraChanges`. Reminder behaviour is verified on the phone before "done". |
| II. Smallest change | Reuses the account-document pattern, the reminder scheduler pattern, `CalendarGrid` (one new optional `markOn` hook) and the Agenda page layout (extracted once, used by both pages). No new dependency. |
| III. Privacy | Medicine data is health data: sealed like every account document; never logged; reaches Google only on the owner's explicit opt-in (default off). |
| IV. One codebase | Dose logic (which doses a day has, "which one?", duration) lives once on the server tool; the app's only own logic is the day-status for the strip and the notification plan, both pure Dart in `features/meds/data` shared by all app platforms. Shared contract change (`activity.meds` → `changed: meds`) updates server and app together. |
| V. Plain words | All strings in the 4 ARB files; Sora's lines through `say!`; tool texts English. |

Gate: PASS. Re-check after design: PASS (no principle bent).

## Project Structure

### Documentation (this feature)

```text
specs/045-medication-reminder/
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/
│   ├── meds-api.md      # GET/PUT /meds
│   └── meds-tool.md     # Sora tool `meds`
└── tasks.md
```

### Source Code

```text
sorarin/server/
├── migrations/009_meds.sql                 # meds table (sub, blob, updated)
└── src/
    ├── models/meds.rs (+ mod.rs)           # Med row model
    ├── actions/records.rs                  # "meds" kind in blob/set_blob
    ├── actions/accounts.rs                 # med_ok validator
    ├── http/handlers/meds.rs (+ mod.rs)    # GET/PUT /meds
    ├── routes/mod.rs                       # routes
    ├── actions/agenda.rs                   # optional Google push of dose slots (recurring events)
    └── services/
        ├── agent.rs                        # register tool spec + dispatch
        └── tools/meds.rs (+ mod.rs)        # the `meds` tool; calendar.rs list includes doses
            prompt.rs                       # routing line for medicines

sora/app/lib/
├── app/router.dart, app/services.dart      # /meds route; 'activity.meds' → 'meds'
├── features/home/view/widgets/home_drawer.dart   # Obat entry
├── features/agenda/view/
│   ├── agenda_page.dart                    # uses the extracted layout
│   └── widgets/day_planner.dart            # NEW: grid + day pager + list layout shared by Agenda and Obat
│   └── widgets/calendar_grid.dart          # optional markOn(day) → check / missed / none
├── features/meds/
│   ├── data/medicine.dart                  # model + fromJson/toJson
│   ├── data/med_days.dart                  # pure: doses on a day, day mark
│   ├── data/meds_repository.dart           # GET/PUT /meds, cache, 'changed: meds' refetch
│   ├── data/meds_reminders.dart (+ _io/_web/_platform)  # pure plan + Android scheduling, actions
│   ├── bloc/meds_cubit.dart
│   └── view/meds_page.dart, widgets/dose_tile.dart, widgets/med_detail_sheet.dart, widgets/med_sheet.dart
├── features/agenda/bloc/agenda_cubit.dart  # daily list includes doses (read-only entries)
└── l10n/app_{id,en,ja,pt}.arb

app/test/features/meds/                      # med_days_test, meds_reminders_test, meds_page_test
```

**Structure Decision**: two existing repos; server holds the brain and storage, app holds the page, the strip mark
and the notifications.

## Complexity Tracking

None.
