# Implementation Plan: MCP connectors

**Branch**: `029-mcp-connectors` (both repos) | **Date**: 2026-12-05 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/029-mcp-connectors/spec.md`; design `docs/superpowers/specs/2026-12-05-mcp-connectors-design.md`.

## Summary

A generic remote MCP client on the sorarin server (streamable HTTP with SSE fallback, OAuth 2.1 + PKCE + dynamic
client registration) keeps each user's connections sealed server-side and exposes them through a `/connectors` API.
`core` offers connector tools to the model at session start; non-read-only tools go through the existing confirmed
plan. The Flutter app adds a Connectors section, a detail page, an add-server form and chat activity labels, built
only from shared looks (`docs/ui-style-guide.md`). The API contract (`contracts/connectors-api.md`) is fixed first so
the frontend and backend teams work in parallel.

## Technical Context

**Language/Version**: Rust (stable, edition per crate) for sorarin server and `core`; Dart/Flutter for the app.

**Primary Dependencies**: server: `laravel-rust` (HTTP, DB, container), its HTTP client as `google.rs` uses, `ring`,
`serde_json`; MCP over plain JSON-RPC 2.0 written in the server (research R1). App: flutter_bloc, existing
`ApiClient`, `url_launcher`, l10n ARB.

**Storage**: Postgres via `records::set_blob` sealed blobs (`accounts::save_secret`, kind `mcp`), one JSON document per
user holding all connections; catalog is a Rust const in the server (like `actions/integrations.rs` `TOOLS`).

**Testing**: server `cargo test` (unit tests for SSRF guard, OAuth metadata parsing, JSON-RPC framing, handler tests
with a fake MCP server); `core` unit tests (tool naming, read-only gating through `check_plan`); Flutter widget tests
(phone 360x740 and desktop 1280x800 at text scale 1.6) and cubit tests.

**Target Platform**: Linux server (sorarin); Android, Windows desktop and web app (sora).

**Project Type**: web service + mobile/desktop app (two repos).

**Performance Goals**: read call answered < 10 s when the remote answers (SC-006); `tools/list` cached so session
start adds one request.

**Constraints**: no openssl/native-tls anywhere; every outbound request through the SSRF guard (https only, no
private/loopback/link-local/CGNAT/metadata IPs, re-checked per redirect, max 5 redirects, 15 s timeout, 1 MiB
response cap); results truncated like `MAX_TOOL_CHARS`.

**Scale/Scope**: first catalog ≤ 22 entries; ≤ 20 connections per user; ≤ 100 tools offered per session (most recent
connections first beyond that).

## Constitution Check

- I Evidence: catalog entries only after a real connect test against the endpoint (research R4); done = tests +
  quickstart run. PASS.
- II Smallest change: reuses sealed blobs, the `rencana` plan gate, `installed_ids` fetch point, ToolTile/state chip,
  FadeAppBar/Readable. No new MCP library (R1). PASS.
- III Privacy: tokens only on the server, sealed AES-256-GCM; devices never see them. PASS.
- IV One codebase: connector tools live in `core` (both devices); the app screen is shared phone/desktop/web. PASS.
- V Plain Indonesian: errors mapped to plain l10n strings; MCP named only on the "Tambah server MCP" option, which is
  the term users know. Bend noted: the custom-server form is inherently technical (an address); it is an optional
  power-user path, never required.

Re-check after design: unchanged, PASS.

## Project Structure

### Documentation (this feature)

```text
specs/029-mcp-connectors/
├── plan.md  research.md  data-model.md  quickstart.md
├── contracts/connectors-api.md
└── tasks.md
```

### Source Code

```text
sorarin/server/src/
├── actions/connectors.rs        # catalog const, Connection document, load/save sealed (kind "mcp")
├── services/mcp/mod.rs          # JSON-RPC client: initialize, tools/list, tools/call (streamable HTTP + SSE)
├── services/mcp/oauth.rs        # RFC 9728/8414 discovery, RFC 7591 DCR, PKCE, token exchange/refresh
├── services/mcp/guard.rs        # SSRF guard: https, IP checks, redirects, limits
├── http/handlers/connectors.rs  # /connectors routes (contract)
└── (route registration where integrations.rs is registered)

sora/core/src/
├── connectors.rs                # fetch tools, name mapping, run via server, read_only gate
├── tools.rs / agent.rs / integrations.rs (check_plan)   # wiring

sora/app/lib/features/integrations/
├── data/connectors_repository.dart
├── bloc/connectors_cubit.dart
├── view/integrations_page.dart            # + Connectors section, Add tile
├── view/connector_detail_page.dart
├── view/add_server_sheet.dart (or page)
└── (chat activity label mapping where activity.* codes are rendered)
app/lib/l10n/app_{en,id,ja,pt}.arb
```

**Structure Decision**: follow the Google integration split (server owns grants and calls, core calls the server,
app shows state). Two worktrees per repo: `wt-backend` (sorarin + sora/core) and `wt-frontend` (sora/app).

## Teams

- **Backend (lead: parent; DeepSeek agents)**: B-guard+client (`services/mcp`), B-oauth (`oauth.rs` + callback),
  B-api (`actions/connectors.rs`, handlers, catalog verification), B-core (`core/src/connectors.rs` + wiring). Worktree
  sorarin `../sorarin-wt-029` and sora `../sora-wt-029-backend`.
- **Frontend (DeepSeek agents)**: F-data (repository + cubit + fakes), F-ui (section, detail, add-server, states,
  l10n), F-chat (activity labels + tests). Worktree sora `../sora-wt-029-frontend`. Works against a fake repository
  matching the contract until the backend lands.

## Complexity Tracking

| Violation | Why Needed | Simpler Alternative Rejected Because |
|-----------|------------|-------------------------------------|
| Own JSON-RPC client instead of a crate | `rmcp` pulls reqwest/tokio features that would bypass laravel's client and the SSRF guard | the three methods used (initialize, tools/list, tools/call) are small |
