---
description: "Tasks for 012 integration states, plans and results in chat"
---

# Tasks: Integration States, Plans and Results in Chat

**Input**: specs/012-integration-chat-states/ (plan.md, spec.md, research.md, data-model.md, contracts/, quickstart.md)
**Tests**: included: the constitution (II) asks new non-trivial logic to leave a test; written before the code they cover.
**Repos**: `sora` = this repo (worktree `../sora-012`); `sorarin` = `C:\Users\donny\dev\sorarin`, branch `012-integration-chat-states`.
**Verification**: no build or test runs per task; one gate before the PR (quickstart.md "Automated").

## Phase 1: Setup

- [X] T001 Create branch `012-integration-chat-states` in sorarin (from its main) for the server tasks
- [X] T002 [P] Add `two_dimensional_scrollables` to app/pubspec.yaml (research.md R7)
- [X] T003 [P] (APIs enabled 2026-12-03: sheets, docs, drive, gmail; consent-screen scopes added by the owner in the console) Enable Google Sheets API in project sora-516305 and add the `spreadsheets` scope to the consent screen's data access (owner-confirmed outward change; docs/google-cloud-setup.md updated with the step)

## Phase 2: Foundational (blocks every story)

- [X] T004 Forward every `activity.*` `Event::Status` as the reply activity and stop setting activity from `Event::Tool` in app/native/hub/src/actors/phone/host.rs (contracts/core-and-app.md "Activity codes")
- [X] T005 [P] Same rule on the desktop: `Out::Status` with an `activity.` prefix pushes the chat `activity` event in host/src/hub.rs (keep `ai_status` for the shell)
- [X] T006 [P] Parse `activity.integration.<tool>.<phase>[|file]` in app/lib/l10n/native_text.dart into a localized line; add the 4 phase strings (with tool and file placeholders) to app/lib/l10n/app_{en,id,ja,pt}.arb
- [X] T007 [P] Test the code parsing and fallbacks (unknown tool/phase → "Working on it…") in app/test/l10n/native_text_test.dart

## Phase 3: User Story 1 - See what Sora is doing (P1) 🎯 MVP

**Goal**: real phases for every integration step. **Independent test**: read a Sora-created sheet; the line shows Menghubungkan → Membaca <name> → answer.

- [X] T008 [US1] Test in core/src/agent.rs `#[cfg(test)]`: a recording Host sees `activity.integration.sheets.connecting` when the installed list is fetched, `…reading|<name>` for a read tool, `…finishing` after integration results, and no integration code for non-integration tools
- [X] T009 [US1] Map integration tools to their tool id and read/write kind in core/src/integrations.rs (one table used by T010 and later the plan gate)
- [X] T010 [US1] Emit the phase codes in core/src/agent.rs: `connecting` around `installed_ids` fetch, `reading` per read call (file name from args / known files), `finishing` after the last integration result of a step; keep `activity()` for other tools
- [X] T011 [P] [US1] Show the tool's `ToolIcon` beside the shimmer line when the activity is an integration code in app/lib/features/chat/view/chat_view.dart (reuse features/integrations/view/widgets/tool_tile.dart)

## Phase 4: User Story 2 - Approve a plan before anything changes (P1)

**Goal**: no write without a confirmed plan. **Independent test**: add two rows: card shown, sheet unchanged; Batal unchanged; Konfirmasi rows appear.

- [X] T012 [US2] Tests in core/src/agent.rs: a direct write-tool call is refused; `rencana` with a non-write or uninstalled call is refused (data-model.md Plan.calls validation); read tools still run without a plan (FR-007); a valid `rencana` ends the turn with a ```plan block whose JSON has no `calls`; `PlanAnswer ok` runs the calls once and a second answer is ignored (data-model.md Plan state); a new user turn expires it; `no` runs nothing
- [X] T013 [US2] Add the `rencana` tool spec (tool, kind, file, steps 1..20, calls ≤ 20 per data-model.md Plan.steps / Plan.calls) and list write tools only as allowed `calls[].name` in core/src/integrations.rs; remove `gmail_draft`, `draft`, `confirmed` and the draft id hash
- [X] T014 [US2] Plan state in core/src/agent.rs: pending plan (id, calls) replacing `draft`/`send_blocked`; `rencana` validates, stores, appends the ```plan block to the reply and ends the turn; any other user turn expires it (data-model.md Plan state)
- [X] T015 [US2] `Agent::answer_plan(id, ok)` in core/src/agent.rs: records `[[plan:<id>:ok|no]]`; ok re-reads the target file's tabs first and, if a tab a call names is gone, runs nothing and asks the model for a new plan (spec Edge Cases); otherwise runs the stored calls in order with phase `working`, stops at the first failure, and lets the model write the summary naming done and not-done steps; no adds a one-line acknowledgement
- [X] T016 [US2] Voice words in core/src/agent.rs: while a plan waits, "ya/oke/konfirmasi/lanjut" → answer ok, "batal/jangan/nggak" → no, else expire (contracts/core-and-app.md "Voice"); test beside T012
- [X] T017 [P] [US2] ~~`UiCommand::PlanAnswer`~~ not needed: the card sends `[[plan:<id>:ok|no]]` through the existing chat send and core recognizes it (contracts/core-and-app.md "Plan answer")
- [X] T018 [P] [US2] Desktop: no new job, same marker through `UiCommand::SendText` (see T017)
- [X] T019 [US2] Split ```plan / ```file blocks out of the reply in app/lib/features/chat/view/reply_text.dart (same way as ```openui)
- [X] T020 [US2] PlanCard widget in app/lib/features/chat/view/widgets/plan_card.dart: tool icon, kind, linked file name, numbered steps, Batal/Konfirmasi; state from the conversation (waiting / confirmed / cancelled / expired, data-model.md Plan state); buttons disabled after one tap
- [X] T021 [US2] Send the answer from the card through the chat bridge (app/lib/features/chat/bloc/chat_cubit.dart) and show `[[plan:…]]` user turns as "Konfirmasi"/"Batal" bubbles
- [X] T022 [P] [US2] Widget test app/test/features/chat/plan_card_test.dart: steps render, one tap sends one answer, a later user turn shows expired, 360 dp and 1.6× text without overflow
- [X] T023 [P] [US2] Plan card strings in app/lib/l10n/app_{en,id,ja,pt}.arb
- [X] T042 [US2] When the Calendar integration is installed, `kalender` create/edit/delete calls go through `rencana` (FR-003) in core/src/agent.rs / core/src/calendar.rs; Agenda-only writes (Calendar not installed) stay direct; test beside T012

## Phase 5: User Story 3 - Existing spreadsheets (P2)

**Goal**: open by link, remember by name, batch edits. **Independent test**: paste link, duplicate November → Desember after Konfirmasi.

- [X] T024 [US3] sorarin tests in server/tests/integrations_tests.rs (mock_workspace): sheets install requires `spreadsheets`; an old drive.file grant lists Sheets as `reconnect`; open by link registers a known file (data-model.md Known file.origin); grid; batch stops at first failure; cell write; Google 403/404 → 404 `integration_file_unreachable`
- [X] T025 [US3] Sheets scope → `spreadsheets` in server/src/actions/integrations.rs `TOOLS` and the install check in server/src/services/google.rs; Sheets health `reconnect` when the grant lacks it
- [X] T026 [US3] Known files: add data-model.md Known file.origin (default `sora`) and Known file.used_at to `FileRecord` in server/src/actions/integrations.rs; include them in `GET /integrations/drive`
- [X] T027 [US3] Google calls in server/src/services/google.rs: spreadsheet metadata (tabs), duplicate/rename via batchUpdate, values batchUpdate/batchClear (USER_ENTERED), map 403/404 to `integration_file_unreachable` (research.md R3; confirm request field bodies against the Sheets reference)
- [X] T028 [US3] Routes and handlers `POST /integrations/sheets/open`, `POST /integrations/sheets/{id}/batch` in server/src/routes/mod.rs and server/src/http/handlers/integrations.rs (contracts/server-sheets.md); add `integration_file_unreachable` to server/ERROR_CODES.md
- [X] T029 [US3] (sheets_tabs folded into sheets_open, which returns the tabs) Core tools `sheets_open(url)`, `sheets_tabs(id)`, `sheets_read(id, tab?)` (read) and `sheets_batch(id, ops)` (write, plan-only) in core/src/integrations.rs; name lookup through the known-file list; test the name lookup and link parsing
- [X] T030 [P] [US3] Map `integration_file_unreachable` to plain words in app/lib/l10n/server_errors.dart and the 4 ARBs

## Phase 6: User Story 4 - Result in the viewer panel (P2)

**Goal**: summary + file card + panel with an editable grid. **Independent test**: after Konfirmasi the panel opens on the new tab; a cell edit shows in Google Sheets.

- [X] T031 [US4] sorarin: `GET /integrations/sheets/{id}/grid` and `PUT /integrations/sheets/{id}/cell` (contracts/server-sheets.md; grid shape data-model.md Sheet grid) in server/src/services/google.rs, handlers and routes; tests in server/tests/integrations_tests.rs
- [X] T032 [US4] Core: after a confirmed Sheets plan, append the ```file block (data-model.md File card) to the reply in core/src/agent.rs; test beside T012
- [X] T033 [US4] Viewer panel host in app/lib/features/viewer/viewer_panel.dart: chat + panel side by side on `WindowSize.expanded` (expand/collapse, close), its own route below; wire into the chat page and app/lib/app/router.dart
- [X] T034 [US4] Sheet viewer in app/lib/features/viewer/sheet/sheet_view.dart: `TableView` with pinned column letters and row numbers, values, bold, fill colour, tab bar, title, saved indicator, open-in-Sheets (url_launcher); data via a repository in app/lib/features/viewer/sheet/sheet_repository.dart (ApiClient)
- [X] T035 [US4] Cell edit in app/lib/features/viewer/sheet/sheet_view.dart: tap → edit field → `PUT cell`; formula cells ask first; failure keeps the old value with a plain message
- [X] T036 [US4] FileCard in app/lib/features/chat/view/widgets/file_card.dart: summary lines + file row; opens the panel; a live (just-arrived) card opens it automatically
- [X] T037 [P] [US4] Widget tests app/test/features/viewer/viewer_panel_test.dart (side by side at 1280, route at 360, expand/close) and app/test/features/viewer/sheet_view_test.dart (grid from a fake server, tab switch, cell edit success/failure, formula confirm)
- [X] T038 [P] [US4] Panel, file card and cell strings in app/lib/l10n/app_{en,id,ja,pt}.arb

## Phase 7: Polish

- [X] T039 Gmail send through `rencana` (FR-015): prompt text and tool descriptions in core/src/integrations.rs no longer mention drafts; test that `gmail_send` only runs from a confirmed plan
- [X] T040 [P] Update specs/010-integrations-marketplace references to the Gmail draft flow and docs/google-cloud-setup.md (Sheets API, spreadsheets scope)
- [ ] T041 PR gate: run quickstart.md "Automated" once (cargo check + affected core tests, sorarin integrations_tests, the listed flutter tests, `dart tool/l10n_check.dart`), then the manual steps on phone and desktop, timing SC-001 (phase ≤ 1 s) and SC-004 (panel ≤ 5 s, cell edit ≤ 5 s) on the phone

## Phase 8: Accuracy, live references, full viewer (FR-017..FR-020)

- [X] T043 sorarin: batch `write` returns what Google stored (FORMULA render, formatted dates) and showed (FORMATTED_VALUE batchGet) per op; batch response adds `tabs` after the run (research.md R10) in server/src/services/google.rs and server/src/actions/integrations.rs; tests in server/tests/integrations_tests.rs
- [X] T044 sorarin: grid reads the whole used range: gridProperties rowCount/columnCount, `cols` up to the sheet's column count (cap 200), `from` row for paging; adds per cell `fg` text colour, `i` italic, `al` alignment, `e` error flag, and the tab's charts (EmbeddedChart spec: basicChart/pieChart type, title, domain and series ranges, anchor) in server/src/services/google.rs and server/src/actions/integrations.rs; tests
- [X] T045 Core check after a confirmed plan: compare each write op's stored content with the plan, list error cells, check tabs, and build deterministic summary lines for the reply and the ```file block `summary` (data-model.md Check) in core/src/agent.rs; IMPORTRANGE #REF! named as "needs access"; tests
- [X] T046 Core tool `hitung` (exact decimal arithmetic, list aggregates) in core/src/calc.rs + tools registration; prompt rule FR-019 and IMPORTRANGE default FR-017 in core/src/integrations.rs; tests
- [X] T047 App viewer: paged rows and all columns, text colour, italic, alignment, error cells, IMPORTRANGE access banner with open-in-Sheets, reload visible cells after a cell edit (app/lib/features/viewer/sheet/); widget tests
- [X] T048 App viewer charts: bar/column/line/area/pie with fl_chart from the chart spec and the grid's values, other types as a named placeholder that opens Sheets (app/lib/features/viewer/sheet/sheet_charts.dart); widget tests
- [X] T049 [P] Strings for T047/T048 in the 4 ARBs

## Dependencies

- Setup → Foundational → US1 → US2. US3 server tasks (T024–T028) can run in parallel with US1/US2 (other repo). US4 needs US2 (plan → file card) and T031.
- Within a story: tests first, core before hubs, hubs before app widgets.

## Parallel examples

- After T004: T005, T006, T007 together (different files).
- US2: T017 and T018 (phone vs desktop hub) together; T022 and T023 together.
- sorarin T024–T028 alongside core T008–T016.

## Implementation strategy

MVP = Phase 1–3 (phases visible). Then US2 (consent gate, the owner's rule), then US3 + US4 together for the payroll flow (SC-003).
