# Tasks: MCP connectors

**Input**: `specs/029-mcp-connectors/` (plan, spec, research, data-model, contracts/connectors-api.md, quickstart)
Owner tags: **[BE]** backend team (sorarin worktree + sora/core worktree), **[FE]** frontend team (sora/app worktree).
Tests are included: the constitution requires one small test for non-trivial logic. Agents write tests; only the lead
runs them.

## Phase 1: Setup

- [ ] T001 [BE] Create branch `029-mcp-connectors` in sorarin and worktrees `../sorarin-wt-029`, `../sora-wt-029-backend`; [FE] worktree `../sora-wt-029-frontend` (lead does this)
- [ ] T002 [P] [BE] Verify each first-wave app's remote MCP endpoint (research R4) and write results in `specs/029-mcp-connectors/research-catalog.md` (in sora backend worktree): URL, auth (none / DCR / pre-registered), verified yes/no + evidence

## Phase 2: Foundational

- [ ] T003 [BE] SSRF guard in `sorarin/server/src/services/mcp/guard.rs`: https only, resolve host, refuse private/loopback/link-local/CGNAT/unique-local/metadata IPs, per-redirect re-check (max 5), 15 s timeout, 1 MiB cap; unit tests for IPv4/IPv6 ranges and a redirect to 127.0.0.1
- [ ] T004 [BE] JSON-RPC MCP client in `sorarin/server/src/services/mcp/mod.rs` (research R1): initialize/initialized, tools/list with cursor, tools/call, streamable HTTP + SSE fallback, `Mcp-Session-Id`, bearer header; all requests through T003; tests against an in-process fake MCP server (JSON and SSE responses)
- [ ] T005 [BE] Connection store in `sorarin/server/src/actions/connectors.rs`: catalog const (data-model.md CatalogEntry.id/url/group/client_env), Connection document sealed as kind `mcp` via `accounts::save_secret`/`load_secret` (data-model.md Connection.id/state/name/tools; limit 20 per data-model.md Validation); tests for load/save round trip and limit
- [ ] T006 [P] [FE] `app/lib/features/integrations/data/connectors_repository.dart`: models + calls for every route in contracts/connectors-api.md via existing `ApiClient`; a `FakeConnectorsRepository` in `app/test/features/integrations/fakes.dart` for widget tests
- [ ] T007 [FE] `app/lib/features/integrations/bloc/connectors_cubit.dart`: load, connect (open authorize_url with url_launcher, poll GET every 2 s up to 2 min / refresh on app resume, research R3), add custom, disconnect; error codes → state; cubit tests

## Phase 3: User Story 1 - Connect an app from the catalog (P1) 🎯 MVP

Independent test: connect a catalog app on one device, see it connected on another.

- [ ] T008 [BE] [US1] OAuth in `sorarin/server/src/services/mcp/oauth.rs` (research R2): RFC 9728/8414 discovery, DCR stored server-wide (data-model.md OAuthClient), PKCE S256, `resource` param, PendingAuth 10 min single-use (data-model.md PendingAuth), token exchange + refresh, `invalid_grant` → reconnect; tests with a fake auth server
- [ ] T009 [BE] [US1] Handlers in `sorarin/server/src/http/handlers/connectors.rs` + route registration: GET /connectors, GET /connectors/{id}, POST /connectors/{id}/connect, GET /connectors/oauth/callback (Indonesian HTML pages, `sora://connectors/done`) per contract; handler tests
- [ ] T010 [BE] [US1] Fill the catalog const with the entries verified in T002 only
- [ ] T011 [FE] [US1] Connectors section on `app/lib/features/integrations/view/integrations_page.dart`: grouped tiles reusing `ToolTile`/`ToolIcon`/`IntegrationStateChip`, same grid rule (2 columns ≥560), loading/empty/error states per style guide
- [ ] T012 [FE] [US1] `app/lib/features/integrations/view/connector_detail_page.dart` + route `/integrations/connectors/:id` in `app/lib/app/router.dart`: FadeAppBar + Readable, GroupCard of actions (read vs. change InfoChip), account, Hubungkan / Hubungkan ulang / Putuskan (confirm destructive)
- [ ] T013 [P] [FE] [US1] l10n keys (prefix `connectors…`) in `app/lib/l10n/app_{en,id,ja,pt}.arb` for every new string and error code
- [ ] T014 [FE] [US1] Widget tests `app/test/features/integrations/connectors_page_test.dart` and `connector_detail_page_test.dart`: phone 360x740 + desktop 1280x800, text scale 1.6, states available/connected/reconnect/error

## Phase 4: User Story 2 - Ask Sora to use a connected app (P1)

Independent test: read from Linear without confirmation; a create shows a plan first.

- [ ] T015 [BE] [US2] Server: GET /connectors/tools and POST /connectors/{id}/call in `connectors.rs` handlers per contract (truncate 12 000, needs_reconnect/unreachable/timeout; calls never touch the quota meter, FR-012); refresh tools on connect; tests
- [ ] T016 [BE] [US2] `sora/core/src/connectors.rs`: fetch tools at session start next to `installed_ids` (core/src/agent.rs), name mapping (research R5), run via server, wrap output (research R6); register read-only tools in `core/src/tools.rs` specs; non-read-only only through `rencana`/`check_plan` in `core/src/integrations.rs`; tests for naming, collision, gating, wrapping
- [ ] T017 [BE] [US2] Emit `activity.connector.read|write` with the connector name from the agent loop (`core/src/agent.rs`)
- [ ] T018 [FE] [US2] Render the two activity codes in chat (where `activity.*` codes are mapped) with l10n `chatActivityConnectorRead/Write`; widget test

## Phase 5: User Story 3 - Add my own MCP server (P2)

- [ ] T019 [BE] [US3] POST /connectors/custom per contract (guard, probe initialize, `exists`, `limit`; name per data-model.md Connection.name ≤60, url per data-model.md Connection.url via guard); tests incl. private address and http URL
- [ ] T020 [FE] [US3] Add-server sheet/page `app/lib/features/integrations/view/add_server_sheet.dart` (LabeledField + theme input, inline error per code), "Tambah server MCP" tile in the Connectors section; widget test

## Phase 6: User Story 4 - Keep connectors healthy (P2)

- [ ] T021 [BE] [US4] DELETE /connectors/{id} (revocation when offered), reconnect state on refresh failure / 401 after refresh; core tells the model the app needs reconnecting; tests
- [ ] T022 [FE] [US4] Reconnect banner/tile state and disconnect flow (confirm destructive, toast), widget test

## Phase 7: Polish

- [ ] T023 [FE] Style check: `rg` line from `docs/ui-style-guide.md` over changed Dart files prints nothing; `flutter analyze` on touched files
- [ ] T024 [BE] `cargo hakari generate` if deps changed; confirm no openssl in sorarin tree; docs line in sorarin README/AGENTS for MCP_CLIENT_<ID> env
- [ ] T025 Lead: quickstart.md automated + manual run, PRs in both repos

## Dependencies

Setup → Foundational (T003→T004→T005 on BE; T006→T007 on FE) → US1 → US2; US3 and US4 after US1 (BE needs T009).
FE works against the fake repository, so FE phases run in parallel with BE phases.

## Parallel examples

- BE: T002 (research) ‖ T003 (guard); later T015 (server) ‖ T016 (core) once T004/T005 exist.
- FE: T011/T012 (pages) ‖ T013 (l10n) ‖ T018 (chat labels).

## Implementation strategy

MVP = Phase 1–3 (connect from catalog) + Phase 4 (use it). Then US3, US4, polish.
