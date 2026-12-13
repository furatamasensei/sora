# Tasks: Medication Reminder

**Input**: Design documents from `specs/045-medication-reminder/`
**Repos**: `sorarin/` (server, branch `feat/045-medication-reminder`) and `sora/` (app, this branch).
**Tests**: constitution II asks one small test per new non-trivial logic; they are listed per story.

## Phase 1: Setup

- [ ] T001 Create branch `feat/045-medication-reminder` in `sorarin/` from `origin/main`

## Phase 2: Foundational (storage + API + app data, blocks every story)

- [ ] T002 Add migration `sorarin/server/migrations/009_meds.sql` creating table `meds (sub text primary key, blob bytea, updated bigint)` like the `finance` table
- [ ] T003 Add `Med` row model in `sorarin/server/src/models/meds.rs` and export it in `sorarin/server/src/models/mod.rs`
- [ ] T004 Add the `"meds"` kind to `blob` and `set_blob` in `sorarin/server/src/actions/records.rs`
- [ ] T005 Add `med_ok`/`meds_prefs_ok` validators in `sorarin/server/src/actions/accounts.rs` enforcing data-model.md `Medicine.name`, `Medicine.amount`, `Medicine.unit`, `Medicine.slots`, `Medicine.start`, `Medicine.end`, `Medicine.total`, `Medicine.taken`, `Prefs.remind`, `Prefs.gcal`; reject client writes of `Medicine.gcal`; unit tests in the same file
- [ ] T006 Add `GET/PUT /meds` handlers in `sorarin/server/src/http/handlers/meds.rs` per contracts/meds-api.md (strip `gcal` on GET, 400 `invalid_meds`), register in `sorarin/server/src/http/handlers/mod.rs` and `sorarin/server/src/routes/mod.rs`
- [ ] T007 [P] Add `Medicine`/`MedSlot`/`MedPrefs` model with fromJson/toJson in `sora/app/lib/features/meds/data/medicine.dart` (data-model.md Medicine, Prefs)
- [ ] T008 Add `MedsRepository` (GET/PUT /meds, prefs cache, refetch on `changed: meds`, writes made offline queued and flushed on the next call like `agenda_pending`) in `sora/app/lib/features/meds/data/meds_repository.dart` following `features/finance/data/finance_repository.dart`; provide it where the other repositories are provided in `sora/app/lib/app/`
- [ ] T009 Map `'activity.meds': 'meds'` in `soraChanges` in `sora/app/lib/app/services.dart`

## Phase 3: US1 Add a medicine by talking to Sora (P1)

Independent test: ask Sora to add a medicine with only its name; it asks each missing detail; the medicine is saved with the right end date.

- [ ] T010 [US1] Create tool module `sorarin/server/src/services/tools/meds.rs` with `spec()` per contracts/meds-tool.md and `run()` for `add`, `update`, `delete`, `list`: `missing` reply listing only absent fields, duration from `days` or `total` (research R7, data-model.md `Medicine.total`, `Medicine.end`), start today or tomorrow when every slot passed; register `pub mod meds;` in `sorarin/server/src/services/tools/mod.rs`
- [ ] T011 [US1] Register `tools::meds::spec()` and dispatch `"meds"` in `sorarin/server/src/services/agent.rs`; emit activity `meds`
- [ ] T012 [US1] Add a routing line for medicines (add, taken, status → `meds`; ask one missing detail at a time; offer default times pagi 07:00, siang 12:00, sore 16:00, malam 20:00) in `sorarin/server/src/services/tools/prompt.rs`
- [ ] T013 [US1] Include today's/the asked day's doses in `calendar list` output in `sorarin/server/src/services/tools/calendar.rs`
- [ ] T014 [US1] Unit tests in `sorarin/server/src/services/tools/meds.rs`: missing fields, 10 tablets ½×2 → 10 days, uneven total → leftover, start tomorrow when slots passed

## Phase 4: US2 Tell Sora a medicine was taken (P1)

Independent test: one open medicine → marked in one turn; two → `matches`, Sora asks which.

- [ ] T015 [US2] Add `take` and `untake` to `sorarin/server/src/services/tools/meds.rs` (research R6; writes data-model.md `Medicine.taken`; `all_taken` when nothing open; same-name medicines told apart by part/amount)
- [ ] T016 [US2] Unit tests in `sorarin/server/src/services/tools/meds.rs`: single open → marked with time, two medicines → matches, named → its earliest open slot, all taken → all_taken

## Phase 5: US3 Ask Sora whether a medicine was taken (P1)

Independent test: one of two doses taken → status names it with time and the other as open.

- [ ] T017 [US3] Add `status` (date default today) to `sorarin/server/src/services/tools/meds.rs` returning taken and open doses
- [ ] T018 [US3] Unit test for `status` today and an earlier date in `sorarin/server/src/services/tools/meds.rs`

## Phase 6: US4 The Obat page (P2)

Independent test: 3-day medicine, day 1 all taken, day 2 one skipped → strip shows check, red mark, number.

- [ ] T019 [P] [US4] Add pure `dosesOn(meds, day)` and `dayMark(meds, day, today)` (data-model.md Derived: Dose, Day mark) in `sora/app/lib/features/meds/data/med_days.dart` with tests in `sora/app/test/features/meds/med_days_test.dart`
- [ ] T020 [US4] Add optional `markOn(DateTime) → DayMark?` to `CalendarGrid` and render a green check (done) or red mark (missed) in place of the number in `_DayCell` in `sora/app/lib/features/agenda/view/widgets/calendar_grid.dart`
- [ ] T021 [US4] Extract the grid + day pager + list layout of `sora/app/lib/features/agenda/view/agenda_page.dart` into `sora/app/lib/features/agenda/view/widgets/day_planner.dart` and make `AgendaPage` use it, behaviour unchanged (`sora/app/test/features/agenda/agenda_page_test.dart` still passes)
- [ ] T022 [US4] Add `MedsCubit` (load, toggle taken with current time, optimistic save + rollback) in `sora/app/lib/features/meds/bloc/meds_cubit.dart`
- [ ] T023 [US4] Add `MedsPage` using `DayPlanner` with `markOn: dayMark` and a dose list in `sora/app/lib/features/meds/view/meds_page.dart`, `widgets/dose_tile.dart` (check to mark/undo), `widgets/med_detail_sheet.dart` (read-only, edit/delete actions), `widgets/med_sheet.dart` (edit form, reusing `bareField`/`GroupCard`)
- [ ] T024 [US4] Add `/meds` route in `sora/app/lib/app/router.dart` and an Obat entry (pill icon) in `sora/app/lib/features/home/view/widgets/home_drawer.dart`
- [ ] T025 [US4] Show doses as read-only entries in the Agenda daily list in `sora/app/lib/features/agenda/bloc/agenda_cubit.dart` and `widgets/agenda_entry_tile.dart`
- [ ] T026 [P] [US4] Add all Obat strings to `sora/app/lib/l10n/app_id.arb`, `app_en.arb`, `app_ja.arb`, `app_pt.arb`
- [ ] T027 [US4] Widget test for the strip marks and toggling in `sora/app/test/features/meds/meds_page_test.dart`

## Phase 7: US5 Repeat reminders until taken (P2)

Independent test: untaken dose → alert at time and +15 min; snooze silences 15 min; reminders off → none.

- [ ] T028 [P] [US5] Add pure `planMedReminders(meds, now, snoozes)` (next 48 h, time + every 15 min to +120, skip taken, honour snooze and data-model.md `Prefs.remind`) in `sora/app/lib/features/meds/data/meds_reminders.dart` with tests in `sora/app/test/features/meds/meds_reminders_test.dart`
- [ ] T029 [US5] Add Android scheduling with actions "Sudah diminum" (PUT taken via `MedsRepository`) and "Tunda 15 menit" (device snooze in prefs) in `sora/app/lib/features/meds/data/meds_reminders_io.dart`, `_web.dart`, `_platform.dart`, following `features/finance/data/debt_reminders_io.dart`; resync on every load/change in `MedsRepository`
- [ ] T030 [US5] Add the reminders on/off and "Kirim ke Google Calendar" switches (data-model.md `Prefs.remind`, `Prefs.gcal`) to `sora/app/lib/features/meds/view/meds_page.dart` settings action

## Phase 8: Google Calendar opt-in (FR-004a)

- [ ] T031 Push/remove one daily recurring event per slot when data-model.md `Prefs.gcal` is on/off, storing `Medicine.gcal`, in `sorarin/server/src/actions/agenda.rs`, called from the `/meds` handler and the `meds` tool save; a Google failure never fails the save

## Phase 9: Polish

- [ ] T032 `flutter analyze` on touched app files; `cargo check -p server` once; run `cargo test -p server meds accounts` and `flutter test test/features/meds test/features/agenda`
- [ ] T033 Phone check of quickstart.md steps 3–8 with one `flutter run -d <phone>`
- [ ] T034 PRs in both repos with the template; deploy server before the app ships

## Dependencies

Setup → Foundational → US1 → (US2, US3 in any order, same file so sequential) ; US4 needs Foundational (app part) and can run parallel to US1–US3; US5 needs US4's T019 data; Phase 8 needs T006 and T010.

## Parallel

- Server stream (T002–T006, T010–T018, T031) and app stream (T007–T009, T019–T030) run side by side.
- Within app: T019, T026, T028 in parallel.

## Strategy

MVP = Foundational + US1–US3 (Sora adds, records and answers). Then US4 page, US5 reminders, then Google opt-in.
