# Tasks: Local MCP

**Input**: `specs/030-local-mcp/` (plan, spec, research, data-model, contracts/local-api.md, contracts/host-protocol.md, quickstart). Starts after `029-mcp-connectors` merges.
Owner tags: **[BE]** backend team (sorarin worktree `sorarin-wt-030`, sora worktree `sora-wt-030-backend`), **[FE]** frontend team (`sora-wt-030-frontend`). Agent tags (S1, S2, H1, H2, H3, C1, F1, F2, F3) = one owner per file. Tests are included (constitution II); agents write tests, only the lead runs them (static checks only for agents).

## Phase 1: Setup
- [ ] T001 [BE] Lead: after 029 merges create branch `030-local-mcp` in sorarin and worktrees `../sorarin-wt-030`, `../sora-wt-030-backend`; [FE] `../sora-wt-030-frontend`
- [ ] T002 [BE] Lead on the real machine: verify Blender setup (research R1 a-e): `install-addon` result, headless enable command, startup script and the add-on's start operator name, tool read/write semantics, `look` image, telemetry env, `BLENDER_MCP_SAFE_MODE`; fetch live the pinned `uv` version + SHA-256 (R5). Write results in `specs/030-local-mcp/research-verify.md` (evidence per item; unverified items stay user steps)
- [ ] T003 [BE] Lead on the real machine: verify Roblox Studio (R2): launcher path exists, `initialize` + `tools/list` works with the switch on, which tools carry `readOnlyHint`, whether Studio can be launched by Sora and whether the switch is a settable setting. Append to `research-verify.md`

## Phase 2: Foundational (server store, host stdio, repository)
- [ ] T004 [BE] [S1] `sorarin/server/migrations/003_local_mcp.sql` per data-model.md (two tables + index)
- [ ] T005 [BE] [S1] `sorarin/server/src/actions/local.rs`: `put_host(sub, host_id, name, report)`, `online_host(sub) -> Option<Host>` (seen ≤ 60 s, newest), `enable/disable/enabled(sub)` (sealed blob kind `mcp_local`), `create_job`, `claim_next(sub, host_id)` (SKIP LOCKED), `finish(job, host_id, result)`, `wait_result(job, secs)`, `sweep()`; sealing via `accounts::seal_bytes/open_bytes`; validation per data-model.md; tests: two pollers one job, wrong host cannot finish, sealed round trip, sweep after 10 min
- [ ] T006 [BE] [S1] `sorarin/server/src/http/handlers/local.rs` + routes in `routes/mod.rs`: `PUT /local/host`, `GET /local/jobs/next`, `POST /local/jobs/{id}/result` per contracts/local-api.md (throttles, limits, `Timeout::none()` on the long-poll); handler tests (answer carries `enabled`, 204 on empty wait uses a 1 s test wait, other account's job 404)
- [ ] T007 [BE] [H1] `sora/host/src/localmcp/stdio.rs` per host-protocol.md (spawn without console window, reader thread, id correlation, timeout, kill on drop, `handshake`, `list_tools` with cursor, `call_tool`); tests against a fake MCP child (a tiny script in `host/tests/fixtures/fake_mcp.py` or a `[[bin]]` test helper) covering list, call with text+image, timeout, child exit, kill on drop
- [ ] T008 [P] [FE] [F1] `app/lib/features/integrations/data/connectors_repository.dart`: add `local`, `supported`, `computer`, `steps` to the item model and parse per contracts/local-api.md (unknown state strings map to `error`); extend `FakeConnectorsRepository` in `app/test/features/integrations/fakes.dart` with local items

## Phase 3: User Story 1 - Set up Blender or Roblox Studio (P1) 🎯 MVP
Independent test: Blender installed, nothing else: Hubungkan reaches Terhubung with at most one confirmation.
- [ ] T009 [BE] [US1] [H2] `sora/host/src/localmcp/catalog.rs` per data-model.md (blender, roblox_studio with reads/always_write/hidden/os/steps from research R1/R2; values re-checked against `research-verify.md`); test: ids equal `["blender","roblox_studio"]`, no tool is in both `reads` and `always_write`
- [ ] T010 [BE] [US1] [H2] `sora/host/src/localmcp/setup.rs` `advance`/`command`/`open_app` per host-protocol.md: detect Blender (standard install folders per OS, Windows registry/Program Files), detect Roblox launcher (`%LOCALAPPDATA%\Roblox\mcp.bat`), download pinned `uv` to `<data>/localmcp/uv/` with SHA-256 check (use `core` HTTP; no PATH, no admin), add-on install + headless enable (T002 command), launch Blender with the startup script, verify; hints are the codes in data-model.md; tests in temp dirs: nothing installed → steps todo/needs_user with `blender_missing`; helper present → skipped; bad checksum → `download_failed` and no partial file left; re-run is idempotent
- [ ] T011 [BE] [US1] [H1] `sora/host/src/localmcp/mod.rs` `Manager`: `new`, `report`, `reconcile` (background threads, per-entry state machine in data-model.md, `needs_user` re-check every 5 s), `read_only` rule, hidden-tool filtering, `stop_all`; tests: report shape equals data-model.md, `execute_blender_code` stays write even with `readOnlyHint=true`, hidden tools absent, disabled entry stops its child
- [ ] T012 [BE] [US1] [H3] `sora/host/src/localmcp/relay.rs` heartbeat half (`host_id`, `start`, PUT `/local/host`, apply `enabled`) + wire into `sora/host/src/lib.rs` (`pub mod localmcp;`) and `hub.rs` (create Manager, start relay after sign-in, `stop_all` on drop); tests: heartbeat body parses as Report, backoff 5→60 s, no request while signed out
- [ ] T013 [BE] [US1] [S2] `sorarin/server/src/actions/connectors.rs` + `http/handlers/connectors.rs` (029 files): `LOCAL` catalog const (ids equal desktop catalog), local items in `GET /connectors` and `GET /connectors/{id}` with state mapping, `steps`, `computer`; `POST /connectors/{id}/connect` (enable, 202) and `DELETE` (disable, 204) for local ids; tests per local-api.md (state mapping table, unsupported 409, offline computer still enables)
- [ ] T014 [FE] [US1] [F1] `app/lib/features/integrations/bloc/connectors_cubit.dart`: `connect` for local items (no browser), poll `GET /connectors/{id}` every 3 s while state is `setup` (stop at connected/error or 10 min), refresh on app resume; cubit tests with the fake
- [ ] T015 [FE] [US1] [F2] `app/lib/features/integrations/view/integrations_page.dart` ("Di komputer kamu" section, tiles via `ToolTile`/`ToolIcon`, `IntegrationStateChip` gains `setup` and `needs_open`, "Belum tersedia" when `supported:false`, computer-offline line) and `view/local_setup_page.dart` + `widgets/setup_step_tile.dart` + route `/integrations/local/:id` in `app/lib/app/router.dart` (FadeAppBar + Readable, GroupCard of steps, button Hubungkan / Putuskan with `confirm(destructive:true)`, step hints from l10n by hint code, "Buka halaman unduh Blender" action for `blender_missing`)
- [ ] T016 [P] [FE] [US1] [F3] l10n keys prefix `localMcp…` in `app/lib/l10n/app_{en,id,ja,pt}.arb`: section title, entry blurbs, each step title per entry, each hint code, states, offline/unsupported lines, buttons
- [ ] T017 [FE] [US1] [F3] Widget tests `app/test/features/integrations/local_section_test.dart`, `local_setup_page_test.dart`: phone 360x740 + desktop 1280x800, text scale 1.6, states available/setup(with needs_user step)/connected/needs_open/error/offline/unsupported

## Phase 4: User Story 2 - Work in the app from the computer (P1)
Independent test: read the Blender scene without confirmation; add a cube through a plan.
- [ ] T018 [BE] [US2] [H1] `Manager::call` (serialise per entry, restart once on crash, reopen closed app once via `setup::open_app`, 100 s cap per call, 12 000-char text cap is the server's; image downsize to ≤1280 px JPEG with the `image` crate; codes `app_closed|unknown_tool|timeout|not_enabled`); tests with the fake child incl. crash and big PNG
- [ ] T019 [BE] [US2] [H3] `relay.rs` job loop half (`GET /local/jobs/next?wait=25`, worker per job, `POST /local/jobs/{id}/result`; never runs a tool not in the Manager's listed tools; one job at a time per entry); tests with a fake server socket: job in, result out, unknown tool refused
- [ ] T020 [BE] [US2] [S2] `GET /connectors/tools` adds local tools (+ `local:true`, `unavailable[]`) and `POST /connectors/{id}/call` for local ids (create job, wait ≤100 s, errors per local-api.md, `image_b64`, text cap 12 000, no quota meter); tests: tool listed only when enabled+online+connected, offline → `unavailable` + `409 computer_offline`, timeout → 504 and late result dropped
- [ ] T021 [BE] [US2] [C1] core: `Tool.local`, `Fetched`/`fetch`, `unavailable` into `prompt_line`, `image_b64` → `ToolOut.image`, error-code → Indonesian model text, local-app prompt lines (host-protocol.md); wire `agent.rs` (029 lines ~506 and ~829); tests: parse `local`/`unavailable`, image decode, each new error code text, write tool of a local app still only via `rencana` (`check_plan`), prompt line mentions an unavailable app

## Phase 5: User Story 3 - Use it from the phone (P1)
Independent test: from the phone, read the Blender scene; plan + Konfirmasi adds the cube on the computer.
- [ ] T022 [BE] [US3] [S1] two computers rule and cross-account isolation in `actions/local.rs::online_host` (newest `seen_at`; a job is created only for the caller's `sub`); tests: two hosts → newest chosen, other account's host never chosen
- [ ] T023 [FE] [US3] [F2] phone layout check of the local section and setup page (no new code expected; fix overflow found by T017 at 360x740) and "komputer tidak aktif" wording on the entry when `computer.online=false`
- [ ] T024 [BE] [US3] Lead: run quickstart steps 4-6 on a real phone + computer, record evidence in `research-verify.md`

## Phase 6: User Story 4 - Healthy and removable (P2)
- [ ] T025 [BE] [US4] [H1] crash handling and idle stop (10 min) in `Manager`, process cleanup on `stop_all` (Windows job object if orphans seen, SC-005); tests: kill child → next call restarts once, second failure → `error`
- [ ] T026 [BE] [US4] [S2] disable path: tools vanish at once for a disabled entry; `unavailable` reason `setup` when enabled but not connected; test
- [ ] T027 [FE] [US4] [F2] disconnect flow on the setup page (confirm destructive, toast) and `needs_open` state line; widget test

## Phase 7: Roblox Studio entry and Polish
- [ ] T028 [BE] Lead: enable the `roblox_studio` entry only after T003 passes (flip `os`/availability in `catalog.rs` and the server `LOCAL` const together); run quickstart 7
- [ ] T029 [FE] [F3] Style check: `rg` line from `docs/ui-style-guide.md` over changed Dart files prints nothing; `flutter analyze` on touched files; all four ARB files have every `localMcp…` key
- [ ] T030 [BE] [S1] `cargo hakari generate` if any dependency changed; confirm `cargo tree -i openssl-sys` matches nothing in sorarin and for `aarch64-linux-android` in `app/native/hub`
- [ ] T031 Lead: automated gate (quickstart), manual run, PRs in both repos (template, Conventional Commits)

## Fixed interfaces
Server and app and core: `contracts/local-api.md`. Host agents H1/H2/H3 and C1: `contracts/host-protocol.md`. Data shapes (Report, Job, tables): `data-model.md`. Agents must not change these without telling the lead.

## File ownership (one owner per file)
| Agent | Files |
|---|---|
| S1 | `sorarin/server/migrations/003_local_mcp.sql`, `server/src/actions/local.rs`, `server/src/http/handlers/local.rs`, `server/src/routes/mod.rs` |
| S2 | `server/src/actions/connectors.rs`, `server/src/http/handlers/connectors.rs` (029 files) |
| H1 | `host/src/localmcp/stdio.rs`, `host/src/localmcp/mod.rs`, `host/tests/fixtures/*` |
| H2 | `host/src/localmcp/catalog.rs`, `host/src/localmcp/setup.rs` |
| H3 | `host/src/localmcp/relay.rs`, `host/src/lib.rs`, `host/src/hub.rs` |
| C1 | `core/src/connectors.rs`, `core/src/agent.rs` (029 files) |
| F1 | `app/lib/features/integrations/data/connectors_repository.dart`, `bloc/connectors_cubit.dart`, `app/test/features/integrations/fakes.dart` |
| F2 | `view/integrations_page.dart`, `view/local_setup_page.dart`, `widgets/setup_step_tile.dart`, `app/lib/app/router.dart` |
| F3 | `app/lib/l10n/app_{en,id,ja,pt}.arb`, `app/test/features/integrations/local_*_test.dart` |

## Dependencies
T001 > T002/T003 (parallel, lead) > everything that needs verified values (T009, T010 use them; the rest can start on the contracts).
BE order: {S1 T004-T006, H1 T007, H2 T009-T010, C1 T021 against the contract} in parallel > {S2 T013, T020, H3 T012, T019} > T011/T018 integrate > T022, T025, T026.
FE works against the fake repository (T008), in parallel with BE.

## Parallel examples
- BE: T004-T006 (S1) ‖ T007 (H1) ‖ T009-T010 (H2) ‖ T021 (C1).
- FE: T015 (F2) ‖ T016 (F3) ‖ T014 (F1) once T008 exists.

## Implementation strategy
**MVP** = Phases 1-5 with the Blender entry: setup (US1), desktop use (US2), phone use through the paired computer (US3). Roblox Studio ships as the second catalog entry in Phase 7 as soon as T003 passes (same code, no new layer). US4 hardening follows MVP.

## Coverage (FR to tasks)
FR-001: T013, T015, T017 · FR-002: T010, T015, T016 · FR-003: T009, T010, T012, T019 · FR-004: T005, T006, T020, T022 · FR-005: T011, T021 (reuses 029 gate) · FR-006: T009, T011 · FR-007: T018, T021 · FR-008: T021 (029 wrapper) · FR-009: T020, T021, T023 · FR-010: T004, T005 · FR-011: T013, T025, T026, T027 · FR-012: T020 · FR-013: T016, T017, T029 · FR-014: T009, T011, T013 (no catalog-specific code outside `catalog.rs`/`setup.rs` and the server `LOCAL` const).
