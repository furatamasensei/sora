# Tasks: Integrations Marketplace

**Input**: `specs/010-integrations-marketplace/` (plan.md, research.md, data-model.md, contracts/, quickstart.md)

**Tests**: yes, test-first in `core/src` and `app/test`. The implementing agent runs no build or test; the parent runs
the commands in quickstart.md at the PR gate.

**Server**: tasks marked `[x] (market-server)` are implemented in parallel by the market-server worker in the sorarin
repository. They are listed here so the whole feature is visible and the app/core contracts match; nothing in this
worktree implements them.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: can run in parallel (different files, no dependencies)
- **[Story]**: US1…US5 from spec.md

---

## Phase 1: Setup (shared infrastructure)

- [x] T001 Write `.specify/feature.json` pointing at `specs/010-integrations-marketplace`
- [x] T002 Write plan.md, research.md, data-model.md, contracts/http.md, contracts/core-tools.md, quickstart.md
- [x] T003 Correct spec.md FR-017 to "withdraws Sorarin's access at Google when no installed tool still needs it"

---

## Phase 2: Foundational (blocking for every story)

- [x] T004 (market-server) Sealed per-account grant record: refresh token, granted scopes, account email, installed
      tool ids with installed_at, Sora folder id, health; one grant per account (research D1)
- [x] T005 (market-server) `GET /integrations` listing all five ids with installed/health/account/installed_at
- [x] T006 (market-server) Read-time fallback: an existing `GoogleToken` row reads as installed, healthy `calendar`
      with `calendar.events` (research D3)
- [x] T007 (market-server) `json_error(status, code, english)` used on every new route, with codes
      `integration_unknown`, `integration_scope_missing`, `integration_code_invalid`, `integration_not_installed`,
      `integration_needs_reconnect`, `integration_file_unknown`, `integration_phone_only` (contracts/http.md)
- [ ] T008 Create `app/lib/features/integrations/data/integrations_repository.dart`: `IntegrationTool` model,
      `load()`, `install(id)`, `uninstall(id)`, `localOnlyCount()`, `syncAgenda()`, per-tool scope map
- [ ] T009 [P] Add the `integrations*` keys to all four ARB files (`app/lib/l10n/app_{en,id,ja,pt}.arb`) and run
      `flutter gen-l10n`
- [ ] T010 Create `core/src/integrations.rs`: tool ids/scopes, `url(cfg)`, `installed(http, cfg)`, the ten tool specs,
      `run` dispatching to the server routes, `gmail_draft`/`gmail_send` draft hash (contracts/core-tools.md)
- [ ] T011 Wire the installed list into `core/src/tools.rs` (`specs(cfg, host, installed)`) and `core/src/agent.rs`
      (field, fetch at session start, clear on 409, prompt line naming uninstalled tools, research D4)

**Checkpoint**: the server contract is live, the repository exists, core can gate its tools.

---

## Phase 3: User Story 1 — Browse and install a tool (P1) 🎯 MVP

**Goal**: Integrasi lists the five tools with their state; a detail page explains what Sora can and cannot do and
installs with only that tool's permission; a computer shows the same states and explains installing is done on the phone.

**Independent Test**: fresh account → drawer → Integrasi → Pasang Google Calendar → only events permission asked →
"Terpasang"; no other screen nudges to connect Google Calendar.

- [ ] T012 [P] [US1] Test `app/test/features/integrations/integrations_page_test.dart`: five rows + state chips at
      360×740, 1280×800 and text scale 1.6, no overflow; tap opens the detail page
- [ ] T013 [P] [US1] Test `app/test/features/integrations/integration_detail_page_test.dart`: can/never lists,
      connected account, Pasang calls `serverAuthCode` with only that tool's scope and POSTs the install, Copot asks for
      confirmation, a computer shows "Pasang dari aplikasi HP" and installs nothing
- [ ] T014 [US1] `app/lib/features/integrations/view/integrations_page.dart` + `widgets/tool_tile.dart` (state chip:
      Pasang / Terpasang / Perlu disambungkan ulang)
- [ ] T015 [US1] `app/lib/features/integrations/view/integration_detail_page.dart` with actions
- [ ] T016 [US1] Route `/integrations` (+ `:id` child) in `app/lib/app/router.dart`; entry in
      `app/lib/features/home/view/widgets/home_drawer.dart`; wiring in `app/lib/app/services.dart`
- [x] T017 (market-server) `POST /integrations/{id}/install`: trade the code, merge the scope, add the id, restore
      health, 400 `integration_scope_missing` when the scope is absent, phone session only
- [ ] T018 [US1] Replace the agenda connect banner/button with a quiet Integrasi link in
      `app/lib/features/agenda/view/agenda_page.dart` and update `app/test/features/agenda/agenda_page_test.dart`

**Checkpoint**: US1 works alone: install one tool, the rest stay off.

---

## Phase 4: User Story 2 — Calendar data follows what is installed (P1)

**Goal**: event writes reach Google only when Calendar is installed and healthy; without it nothing mentions Google;
failed pushes are queued.

**Independent Test**: without Calendar, add events and read today's schedule; then install and add one: it shows in
both.

- [x] T019 (market-server) Agenda writes push to Google only when `calendar` is installed and healthy; failed pushes
      stay queued and are sent after reconnect (FR-007/018)
- [x] T020 (market-server) `POST /calendar/connect` = install `calendar`; `GET /calendar/status` = installed && ok
- [ ] T021 [US2] Keep the `kalender` tool pointed at `/agenda` in `core/src/tools.rs` and cover in
      `core/src/integrations.rs` tests that no Google call happens from a device (server decides)

**Checkpoint**: Calendar is optional and nothing is lost either way.

---

## Phase 5: User Story 3 — Offer to sync what Sorarin already holds (P1)

**Goal**: after installing Calendar with unsent agenda events, a sheet offers the two-way sync; the action stays on the
Calendar tool page and reports sent/received.

**Independent Test**: 5 events in Sorarin, 3 in Google, "Samakan" → 8, no duplicates, counts shown.

- [x] T022 (market-server) `GET /integrations/calendar/sync-offer` → `{"local_only": n}`
- [x] T023 (market-server) `POST /agenda/sync` reports `{"sent": n, "received": m}`, never duplicating a mirrored
      event, newest edit wins, a local delete is not resurrected (FR-009/010)
- [ ] T024 [P] [US3] Test the sync offer in `app/test/features/integrations/integration_detail_page_test.dart`: shown
      only when `local_only > 0`, "Samakan" calls `/agenda/sync` and shows the counts, "Nanti saja" closes; absent on a
      computer; Calendar detail offers "Samakan sekarang"
- [ ] T025 [US3] `app/lib/features/integrations/view/widgets/sync_offer_sheet.dart` + install flow in
      `integrations_page.dart` / `integration_detail_page.dart` using `showAdaptiveSheet`

**Checkpoint**: events saved before installing are not stranded.

---

## Phase 6: User Story 4 — Sora works with Sheets, Docs, Drive and Gmail (P2)

**Goal**: the model is offered only installed tools, links every file it makes, saves into the Sora folder and never
sends mail without a confirmed draft.

**Independent Test**: install Gmail only, email yourself and confirm; ask to read the inbox and be told only sending is
possible.

- [x] T026 (market-server) Sheets routes (create/append/read), Docs routes (create/append/read), Drive routes
      (save an attachment, list every Sora file), Gmail send; every created file in the "Sora" folder and in the
      per-account file index; unknown id → 404 `integration_file_unknown`
- [ ] T027 [P] [US4] Test `tools::specs` gating and each tool's request/response in `core/src/integrations.rs` and
      `core/src/tools.rs`: absent when not installed, offers both gmail tools when installed, signed out never calls the
      server
- [ ] T028 [P] [US4] Test `gmail_send` refusals: no draft, wrong draft, `confirmed` not true; and that `gmail_draft`
      performs no HTTP call
- [ ] T029 [US4] Integration tool specs + `run` in `core/src/integrations.rs`; registry in `core/src/tools.rs`;
      prompt line for uninstalled tools in `core/src/agent.rs`

**Checkpoint**: each tool is useful on its own once installed.

---

## Phase 7: User Story 5 — Uninstall and connection health (P2)

**Goal**: Copot withdraws access when nothing is left, keeps Sorarin's data, and a withdrawn grant shows "Perlu
disambungkan ulang" everywhere.

**Independent Test**: remove access in Google settings → Calendar shows reconnect; events keep saving; reconnect sends
the queued ones.

- [x] T030 (market-server) `DELETE /integrations/{id}`: remove the id, revoke at Google and delete the grant when the
      last tool is gone, keep Sorarin's data
- [x] T031 (market-server) A refresh failing with `invalid_grant` marks the grant broken: all installed tools report
      `reconnect`, tool routes answer 409 `integration_needs_reconnect`, a successful install/reconnect restores health
- [ ] T032 [US5] Reconnect action ("Sambungkan ulang") in `integration_detail_page.dart` reuses the install path; the
      state chip shows the reconnect state; Copot's confirmation names what stops working
- [ ] T033 [US5] A 409 from any integration tool clears the cached installed list in `core/src/agent.rs` so the next
      turn refetches (FR-018 reporting)

**Checkpoint**: access can be taken back as easily as given.

---

## Phase 8: Polish & cross-cutting

- [ ] T034 [P] All `integrations*` keys exist in id/en/ja/pt with `@` descriptions in `app_en.arb`; JSON parses
- [ ] T035 [P] Localization of every new screen checked with `dart analyze` on the touched files and the four ARBs
- [ ] T036 Run `flutter gen-l10n` and confirm `build/l10n_untranslated.json` holds no `integrations` key
- [ ] T037 Tests listed for the parent in the report (quickstart.md commands), including the agenda and drawer tests
      touched by the one-entry/one-link change

---

## Dependencies & order

```text
T001–T003 → T004–T007 (server) → T008–T011 → T012–T018 (US1) → T019–T021 (US2) → T022–T025 (US3)
→ T026–T029 (US4) → T030–T033 (US5) → T034–T037
```

US2/US3 depend on US1's install path; US4/US5 depend on the gating in T011. Server tasks (T004–T007, T017, T019–T020,
T022–T023, T026, T030–T031) are delivered by the market-server worker in parallel and are marked done here.

## Implementation strategy

MVP = Phase 1–3: the marketplace (list, detail, install, route, drawer, quiet agenda link) over the server contract.
Then US2/US3 (calendar behaviour and sync offer), then US4 (the four tools), then US5 (uninstall/health), then polish.
Each story is testable on its own; US2–US5 only need the server routes that the market-server worker ships.
