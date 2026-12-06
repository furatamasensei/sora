# Implementation Plan: Local MCP

**Branch**: `030-local-mcp` (both repos) | **Date**: 2026-12-05 | **Spec**: [spec.md](spec.md)
**Input**: `specs/030-local-mcp/spec.md`; builds on `specs/029-mcp-connectors` (starts after 029 merges; rebase first).

## Summary
The computer runs each local MCP server (Blender's, Roblox Studio's) as a stdio child process from a fixed catalog and sets it up step by step by itself. It reports its entries and tools to the Sorarin server (heartbeat) and long-polls the server for jobs. The server presents local entries inside the 029 `/connectors` API (list, detail, connect, tools, call), so `core` (both devices) and the app need almost no new code: a phone call to `POST /connectors/{id}/call` becomes a job the computer runs. Writes use 029's confirmed `rencana` gate; results are text and the existing photo card. The catalog is fixed; the layer is generic (FR-014).

## Technical Context
**Language**: Rust (host, core, sorarin server), Dart/Flutter (app).
**Dependencies**: none new in `host` except already present (`image`, `serde_json`, `ureq` through core); server: laravel-rust, `ring`/sealing already used; app: existing cubit/repository stack. No `rmcp`, no tokio in host for this (research R4).
**Storage**: Postgres `local_hosts`, `local_jobs` (migration 003, sealed payloads); enabled set in sealed blob kind `mcp_local`; computer keeps `host_id` and its helper files (pinned `uv`) in the app data folder.
**Testing**: host unit tests (stdio client against a tiny fake MCP child process written as a test binary or `cargo test` helper script, step detection with temp dirs, read-only rule); server tests (job claim/skip-locked, sealed round trip, handler tests, enabled-set filtering); core tests (new fields, error mapping, image); Flutter widget tests (phone 360x740, desktop 1280x800, text scale 1.6). Real-machine verification (T002, T003, quickstart) with Blender and Roblox Studio.
**Target**: Windows desktop first (macOS paths as constants, not tested), Android phone, web unaffected (it lists entries, cannot reach a computer unless one is online, same as phone).
**Performance**: read call from phone ≤ 10 s total (SC-002): job pickup ≤ 1 s (long-poll with 500 ms DB poll), local call time dominates; heartbeat 20 s.
**Constraints**: no openssl/native-tls; no free command ever accepted from the network; sealed payloads; job rows ≤ 10 min; host never runs a tool absent from its own listed tools.
**Scale**: ≤ 2 entries now, ≤ 8 by design; a few computers per account.

## Constitution Check
- I Evidence: both catalog entries enabled only after a real-machine run (T002, T003); done = tests + quickstart. PASS.
- II Smallest change: reuses 029 routes, tool naming, `rencana` gate, wrapper, photo piece, tiles/state chip; one new server module + one new host module; no new MCP crate. PASS.
- III Privacy: payloads and results sealed and short-lived; feedback/telemetry tools hidden; helper binary pinned and hash-checked; local socket bound to 127.0.0.1. PASS.
- IV One codebase: contract in server + core (shared by phone and computer); only the process launcher is computer-only (`host`), as `Host::extra_tools` already is. PASS.
- V Plain Indonesian: all UI and model-facing user text Indonesian everyday words; hint codes mapped to l10n; no ports, paths or commands shown. Bend: brand names (Blender, Roblox Studio) and the app's own switch label are quoted as the app shows them.

Re-check after design: unchanged, PASS.

## Project Structure
Docs: `specs/030-local-mcp/{spec,plan,research,data-model,quickstart,tasks}.md`, `contracts/{local-api,host-protocol}.md`.

```text
sorarin/server/
├── migrations/003_local_mcp.sql
└── src/
    ├── actions/local.rs                 # hosts, jobs, claim, sealed IO, enabled set
    ├── http/handlers/local.rs           # PUT /local/host, GET /local/jobs/next, POST /local/jobs/{id}/result
    ├── actions/connectors.rs            # (029 file) + LOCAL catalog, local items in list/detail/tools
    ├── http/handlers/connectors.rs      # (029 file) connect/delete/call branches for local ids
    └── routes/mod.rs                    # register /local routes
sora/host/src/localmcp/
├── mod.rs        # Manager, CallResult, read_only rule, image downsize
├── stdio.rs      # stdio JSON-RPC client
├── catalog.rs    # ENTRIES (blender, roblox_studio)
├── setup.rs      # steps: detect, pinned uv, add-on, open app, verify
└── relay.rs      # heartbeat + job loop + host_id
sora/host/src/lib.rs, hub.rs             # mod localmcp; create + start + stop_all
sora/core/src/connectors.rs, agent.rs    # Fetched/unavailable, local flag, image, error mapping, prompt (029 files)
sora/app/lib/features/integrations/
├── data/connectors_repository.dart      # (029) + local fields, steps
├── bloc/connectors_cubit.dart           # (029) + poll steps while setup
├── view/integrations_page.dart          # (029) + "Di komputer kamu" section
├── view/local_setup_page.dart           # detail for local entries: steps card, computer line, actions
└── widgets/setup_step_tile.dart         # one step row (state icon, title, hint)
app/lib/l10n/app_{en,id,ja,pt}.arb       # prefix localMcp…
```

## Teams and agents
- **Backend team** (lead: parent, DeepSeek agents; worktrees `sorarin-wt-030`, `sora-wt-030-backend`):
  S1 server store+handlers (`actions/local.rs`, `handlers/local.rs`, migration, routes); S2 server connectors integration (the 029 files, after S1's interface); H1 host stdio+Manager (`stdio.rs`, `mod.rs`); H2 host catalog+setup (`catalog.rs`, `setup.rs`); H3 host relay+wiring (`relay.rs`, `lib.rs`, `hub.rs`); C1 core (`connectors.rs`, `agent.rs`). Parallel groups: {S1, H1, H2, C1} then {S2, H3}.
- **Frontend team** (worktree `sora-wt-030-frontend`): F1 data+cubit (repository, cubit, fakes); F2 UI (page section, setup page, step tile); F3 l10n (4 ARB files) and widget tests. F-chat needs no work (029 activity labels reused).
- Real-machine verification and catalog enabling: lead, with the user's machine (Blender and Roblox Studio installed).
- Fixed interfaces: `contracts/local-api.md` (server/app/core), `contracts/host-protocol.md` (host agents, core). Each file has exactly one owner; the 029 files touched by S2, C1, F1, F2 are edited only by that agent in this feature.

## Complexity Tracking
| Choice | Why needed | Simpler alternative rejected because |
|---|---|---|
| Postgres job queue + long-poll | phone and computer are on different networks; server may have several replicas | in-memory queue breaks on replica change; LAN breaks off-WiFi |
| Own stdio JSON-RPC client in `host` | same reason as 029 R1: no new dependency tree in the workspace-hack | `rmcp` pulls tokio/reqwest features |
| Pinned `uv` download | the Blender server is only distributed as a `uvx` Python package | asking the user to install uv breaks constitution V |
| Reviewed read list in catalog | Roblox's tools may not carry `readOnlyHint`; without it every read needs a plan | treating all as writes makes the feature unusable; trusting the app's own flag alone is unreviewed |
