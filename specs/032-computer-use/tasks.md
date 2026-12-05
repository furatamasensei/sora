# Tasks: Computer use

**Input**: `specs/032-computer-use/` (plan, spec, research, data-model, contracts/anthropic-messages.md, contracts/host-interfaces.md, quickstart)
Owner tags: **[BE]** backend team (sub-owner H1-H4 host, S1 server), **[FE]** frontend team (F1-F3). Tests are included (constitution II). Agents write tests and list the commands; only the lead runs them at the PR gate. No task makes a real paid call.

## Fixed interface (all agents)
Exact signatures and JSON: `contracts/host-interfaces.md` (Rust traits `Screen`, `Input`, `Ui`, `run_task`, `ComputerState`, `UiCommand` variants, Dart cubit) and `contracts/anthropic-messages.md` (request/response/refusals/actions). Constants: `MAX_STEPS 40`, `MAX_SECS 600`, `KEEP_SHOTS 3`, `LONG_EDGE 1280`, `JPEG_Q 70`, hotkey Ctrl+Alt+S, tool name `kendalikan_komputer`, activity code `activity.computer`, prefs keys `computer_use_enabled`, `computer_use_consented`. One file has one owner; shared files are touched only by the named owner.

## File ownership
- H1: `host/src/computer/capture.rs`. H2: `host/src/computer/input.rs`. H3: `host/src/computer/{mod,anthropic}.rs`, `host/src/lib.rs`, `host/src/assistant.rs`, `host/Cargo.toml`. H4: `host/src/computer/stop.rs`, `host/src/hub.rs`, `app/native/hub/src/signals/mod.rs`, `app/native/hub/src/actors/desktop.rs`. S1: sorarin `server/src/actions/{proxy,meter}.rs`. F1: `app/lib/features/computer_use/bloc/*`, `.../data/*`. F2: `.../view/{computer_use_tile,computer_use_setting,computer_consent_sheet}.dart` + the two one-line inserts. F3: `.../view/computer_bar.dart`, chat activity label, l10n `.arb` (F3 owns the arb files; F1/F2 send F3 their keys in the task note, or F3 adds keys listed in plan T020).

## Phase 1: Setup

- [ ] T001 [BE] H3: re-read the full Anthropic computer-use doc page and fix `contracts/anthropic-messages.md` if the toolset name, headers or action inputs differ; record the date in `research.md` R3
- [ ] T002 [BE] H3: add `[target.'cfg(windows)'.dependencies] windows = { version = "0.62", features = [...] }` to `host/Cargo.toml` (research R5); lead runs `cargo hakari generate` and `cargo tree -i openssl-sys --target aarch64-linux-android` at the gate
- [ ] T003 [BE] H3: `pub mod computer;` in `host/src/lib.rs`; empty module files with the traits and constants from `contracts/host-interfaces.md` so H1, H2, H4 compile against them

## Phase 2: Foundational

- [ ] T004 [P] [BE] S1: `sorarin/server/src/actions/proxy.rs`: add `anthropic` provider (`messages`, `ANTHROPIC_API_KEY`), `x-api-key` + `anthropic-version: 2023-06-01` instead of Bearer for it, non-stream only, cost branch `"anthropic" => meter::anthropic_cost(&bytes, &model)`; keep quota gate and `byok::capability` returning None for it; update the `only_sora_calls_are_open` test with `anthropic/messages` open and `anthropic/complete`, `anthropic/messages/x` closed (FR-005, FR-006)
- [ ] T005 [P] [BE] S1: `sorarin/server/src/actions/meter.rs`: `computer_request(body) -> Result<Vec<u8>, &'static str>` (contracts: model rewrite to `COMPUTER_USE_MODEL`, exactly one toolset tool, stream false, `max_tokens` ≤ 2048, body ≤ 6 MiB, ≤ 4 images) and `anthropic_cost(reply, model)` with a price const table whose values are "price to fetch" (placeholder `0.0` entries make the test fail loudly until filled); tests per refusal row and for cost from a canned `usage`
- [ ] T006 [P] [BE] H1: `capture.rs`: `Screen` trait, `Frame`, `scale_for`, `to_jpeg_scaled`, `to_real` (pure functions, tested for 1920x1080, 3840x2160, 1366x768, 800x600 never upscaled, clicks within 2 px at scale factors 1.0, 1.5, 2.0 equivalents); Windows `GdiScreen` (DPI aware, BitBlt of the primary monitor)
- [ ] T007 [P] [BE] H2: `input.rs`: `Input` trait, `Button`, key-chord parser (`ctrl+shift+t`, `Return`, `Page_Down`, `F5`, `super`; unknown key = Err with the key name), Windows `SendInputBackend` (absolute virtual-desk move, UTF-16 unicode typing, wheel/hwheel 120 per notch, UIPI failure = Err text); parser and normalization tests run everywhere, `SendInput` code `#[cfg(windows)]`, one `#[ignore]` real test
- [ ] T008 [P] [FE] F1: `app/lib/features/computer_use/bloc/computer_use_cubit.dart` + `data/computer_use_prefs.dart`: state and methods exactly as `contracts/host-interfaces.md` C; `available` = Windows desktop; sends `SetComputerUse` at `load()` and on every change; cubit tests with fake prefs and fake signal sender (including: restart keeps value, consent only once, disable sends off)
- [ ] T009 [P] [BE] H4: `app/native/hub/src/signals/mod.rs` add `UiCommand::SetComputerUse`, `UiCommand::StopComputer`, `ComputerState`; `host/src/hub.rs` + `actors/desktop.rs`: `SetComputerUse` calls `computer::set_enabled`, `StopComputer` calls `computer::request_stop`, listener sends `ComputerState` (also `ending` at the end); generated Dart bindings are produced by the lead's `rinf gen` at the gate

## Phase 3: User Story 1 - Turn computer control on or off (P1) MVP

Independent test: switch off = no tool offered and no action; on = tool offered.

- [ ] T010 [BE] [US1] H3 `host/src/computer/mod.rs`: `enabled()/set_enabled()/available()/tool_spec()` (tool spec empty unless `enabled() && available()`); tests: off by default, set_enabled(false) calls `request_stop`, spec empty when off, non-empty when on (on Windows)
- [ ] T011 [BE] [US1] H3 `host/src/assistant.rs`: `laptop_tools()` appends `computer::tool_spec()`; `run_laptop_tool` for `computer::TOOL` refuses with "kontrol komputer sedang mati" when `!enabled()` (defense in depth, FR-002); system info line (`sysinfo`) mentions it only when enabled
- [ ] T012 [FE] [US1] F2 `computer_consent_sheet.dart`: plain explanation (whole screen is seen by the AI, mouse and keyboard are used, stop with the bar or Ctrl+Alt+S, off at any time), Aktifkan / Batal, using shared sheet/button looks from `lib/core/widgets` and `lib/app/theme.dart`
- [ ] T013 [FE] [US1] F2 `computer_use_tile.dart` (Integrasi, ToolTile look, state chip Mati/Aktif/"belum tersedia di perangkat ini") and `computer_use_setting.dart` (Settings switch row); one-line inserts in `integrations_page.dart` and `settings_page.dart` (coordinate with the 029 FE team's edits to the same files); both read the one cubit
- [ ] T014 [FE] [US1] F3 l10n keys `computerUse*` in `app/lib/l10n/app_{en,id,ja,pt}.arb` for tile, setting, consent, unavailable, endings, bar, activity label
- [ ] T015 [FE] [US1] F2 widget tests `app/test/features/computer_use/{tile,setting,consent}_test.dart`: phone 360x740 and desktop 1280x800, text scale 1.6, states off/on/unavailable; Batal keeps off

## Phase 4: User Story 2 - Ask Sora to do something on the computer (P1) MVP

Independent test: with a scripted fake model, "open Notepad and type" yields the expected calls to a fake `Input`.

- [ ] T016 [BE] [US2] H3 `host/src/computer/anthropic.rs`: `request_body` (system text per contract incl. data-not-instructions line FR-011, cache_control on system, toolset with zoom disabled), `parse_reply`; tests with canned replies (tool_use, text-only end, `max_tokens` stop)
- [ ] T017 [BE] [US2] H3 `host/src/computer/mod.rs` `run_task`: loop per `contracts/anthropic-messages.md` (first call, action execution table, 300 ms settle + screenshot per action, batch rule with the skipped-block text, unknown member error, keep last `KEEP_SHOTS` images, coordinates through `to_real`, one retry on network error); the `Ui` bar goes running=true before the first action and false at every ending; tests with scripted fake `Http`, `Screen`, `Input`, `Ui`: type-in-notepad script, drag, scroll, key chord, batch failure, only 3 screenshots in the third request body, bar order (FR-004, FR-007, FR-010, FR-011)
- [ ] T018 [BE] [US2] H3 `host/src/assistant.rs`: `run_laptop_tool` for `computer::TOOL`: reads base and token from the assistant config (`cfg.llm.url` with `/openrouter` replaced by `/anthropic`, session token as key; same source the assistant already uses), runs `run_task` with the Windows `GdiScreen`/`SendInputBackend`, emits `Event::Status("activity.computer")` and `Event::Tool` per step through the existing host emit, returns `Ending.summary`; test of the URL derivation and of no-key (plain error) (FR-005)
- [ ] T019 [BE] [US2] S1 server: tests that a full scripted exchange through `proxy::forward` with `upstream_base()` fake charges `RecordAiUsage` with the price-table cost and returns the body unchanged; refusal when subscription inactive and when quota used up (FR-006)
- [ ] T020 [FE] [US2] F3 chat: map `activity.computer` to the l10n label `chatActivityComputer` where `activity.*` codes are rendered (`app/lib/features/chat/view/chat_view.dart` area, find the mapping); widget test

## Phase 5: User Story 3 - See it and stop it at any moment (P1) MVP

Independent test: stop at any step: no further `Input` call, bar closed.

- [ ] T021 [BE] [US3] H4 `host/src/computer/stop.rs`: `STOP` atomic, `request_stop()`, `arm()` with `RegisterHotKey` Ctrl+Alt+S on its own message-loop thread, `Drop` unregisters; armed only while a task runs; test: `request_stop` sets the flag, a second arm while armed returns Err, non-Windows `arm()` returns Err (hotkey press itself is manual-test only)
- [ ] T022 [BE] [US3] H3 `run_task`: check `STOP`, `cancelled()` and `enabled()` before every action, before every model call and every 100 ms inside `wait`; at stop finish the current action only; ending `Stopped` with summary "dihentikan setelah N langkah"; refuse to start if `Ui::bar(true, 0)` or `arm()` fails (US3 scenario 3); clicks inside the bar rectangle (top center 420x56, reported by `Ui`) are refused with an error result; tests: stop after step 3 means zero further `Input` calls, switch-off mid-task, bar failure means no input, click on bar refused (FR-002, FR-007, FR-008)
- [ ] T023 [FE] [US3] F3 `computer_bar.dart` + wiring in the app shell: on `ComputerState.running` switch the window to the compact always-on-top bar through `window_manager` (remember and restore bounds), show "Sora sedang mengendalikan komputer", step n/max, Stop button (`cubit.stop()`); if the window change throws, send `StopComputer` and show the plain message; widget test with fake cubit and fake window controller (shown within the first state, closed on ending)
- [ ] T024 [FE] [US3] F1 cubit: handle `ComputerState` stream (running, step, ending), expose to bar and tile; test

## Phase 6: User Story 4 - Limits so a task cannot run away (P2)

- [ ] T025 [BE] [US4] H3 `run_task`: step cap, `MAX_SECS` wall clock, `TASK_TOKENS_CAP` from summed usage (cache tokens included); endings `StepCap`, `TimeCap`, `TokenCap` with the plain summaries; 402 → `Quota` ("kuota habis"); network error retried once after 2 s then `Failed` ("tidak tersambung"); capture/input errors fed to the model twice, then `Failed`; tests: endless mock model makes exactly 40 calls (SC-004), time cap with a fake clock, token cap, 402 stops at once (FR-009, FR-013)
- [ ] T026 [BE] [US4] H3 no-storage check: test that no file is written (temp dir snapshot) during a task and that log lines hold only action names and counts (FR-012)
- [ ] T027 [FE] [US4] F3 l10n endings (`computerUseEnding{Done,Stopped,StepCap,TimeCap,TokenCap,Failed,Quota}`) shown by the bar for 3 s after the end when the window is restored; widget test

## Phase 7: Polish and gate

- [ ] T028 [FE] F1 to F3 style check: `rg` line from `docs/ui-style-guide.md` over changed Dart files prints nothing; `flutter analyze` on touched files
- [ ] T029 [BE] H3/S1 docs: `ANTHROPIC_API_KEY`, `COMPUTER_USE_MODEL` in the sorarin README/AGENTS; note in sora AGENTS.md that Windows computer use needs the hotkey and window bar
- [ ] T030 Lead: fetch live pricing (Anthropic, allowed model), fill the price table and `TASK_TOKENS_CAP`, run ONE real sample task with the exact request and read its real cost from the usage record, then decide caps; run the automated list in `quickstart.md`, manual steps 1-5 on a Windows machine, PRs in both repos

## FR coverage
FR-001 T008, T012-T013 | FR-002 T010-T011, T022 | FR-003 T008, T010, T013 | FR-004 T017 | FR-005 T004, T018 | FR-006 T004-T005, T019 | FR-007 T017, T022-T023 | FR-008 T021-T022 | FR-009 T025 | FR-010 T006, T017 | FR-011 T016-T017 | FR-012 T026 | FR-013 T025, T027 | FR-014 T014-T015, T028 | FR-015 every test uses fakes (T017, T019, T025).

## Dependencies
T001-T003 first (H3). T004-T009 in parallel (different files). US1 needs T008-T010. US2 needs T006, T007, T016 (T017 needs the traits from T003). US3 needs T017 (T022 edits `run_task`: H3 owns it, H4 provides `stop.rs`). US4 after US2. FE works against a fake cubit/signals until T009 lands.

## Parallel examples
- BE: S1 (T004, T005) ‖ H1 (T006) ‖ H2 (T007) ‖ H4 (T009, T021).
- FE: F1 (T008) ‖ F2 (T012, T013) ‖ F3 (T014, T023).

## Implementation strategy
MVP = Phases 1-5: switch on/off with consent, run a task on Windows, bar + hotkey stop. Phase 6 caps and plain endings follow immediately (T025 is required before any real-model sample: do not run a real sample before the step cap exists). Then polish and the lead's pricing sample.
