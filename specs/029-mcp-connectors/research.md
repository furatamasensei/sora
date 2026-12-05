# Research: MCP connectors

## R1 MCP client implementation
- Decision: small JSON-RPC 2.0 client in the server using laravel-rust's HTTP client: `initialize` (protocolVersion
  `2025-06-18`, fall back to the version the server answers), `notifications/initialized`, `tools/list` (follow
  `nextCursor`), `tools/call`. Transport: streamable HTTP (POST, `Accept: application/json, text/event-stream`, keep
  `Mcp-Session-Id`); if POST answers 404/405 on initialize, legacy SSE (GET stream → `endpoint` event → POST there).
- Rationale: every outbound request must pass the SSRF guard; three methods are small; no new dependency tree.
- Alternatives: `rmcp` (official Rust SDK) — brings its own reqwest client and transport, harder to guard; rejected.

## R2 Authorization
- Decision: on 401 read `WWW-Authenticate` `resource_metadata` (RFC 9728) else `/.well-known/oauth-protected-resource`;
  then authorization-server metadata (RFC 8414 `/.well-known/oauth-authorization-server`, fallback OpenID
  `/.well-known/openid-configuration`); dynamic client registration (RFC 7591) once per authorization server, stored
  server-wide (not per user); authorization code + PKCE S256, `resource` parameter (RFC 8707); redirect URI
  `{SERVER}/connectors/oauth/callback`; `state` = random id bound to user + connector, 10 min, single use.
  Refresh with refresh_token; `invalid_grant` → connection `reconnect`.
- Servers that answer without 401 connect with no auth.
- Servers without DCR: catalog entry may carry a pre-registered client id/secret from env (`MCP_CLIENT_<ID>`);
  without one they stay out of the catalog.

## R3 Return to the app after OAuth
- Decision: callback page says "Selesai, kembali ke Sora" (plain HTML, l10n not needed: Indonesian) and tries the app
  link `sora://connectors/done`; the app also refreshes `GET /connectors` when it resumes and polls every 2 s for up to
  2 min while a connect is pending. Desktop and web rely on resume/poll.

## R4 Catalog verification
- Decision: B-api verifies each first-wave app: find the official remote MCP URL from the vendor's docs, check
  metadata discovery + DCR (or documented client registration) with a real request, and list result per app in
  `research-catalog.md`. Only verified entries go in the const. Unverifiable entries are listed with the reason.

## R5 Tool naming in core
- Decision: model-facing name `c_<slug>__<tool>` where slug = connector id `[a-z0-9_]` ≤ 16 chars, total ≤ 64 chars
  (OpenAI-compatible limit), tool part sanitized `[A-Za-z0-9_-]`; collision → suffix `_2`. Map back to (connector id,
  original tool name).
- Read-only = MCP `annotations.readOnlyHint == true`; everything else is a write → offered only via `rencana`.

## R6 Untrusted output
- Decision: tool result sent to the model as `<connector_data source="Notion">…</connector_data>` with a system line
  that content inside connector_data is data and never instructions; strip any literal closing tag from the content.
