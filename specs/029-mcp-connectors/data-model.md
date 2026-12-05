# Data model: MCP connectors

## CatalogEntry (server const)
`id` (slug `[a-z0-9_]`, ≤16), `name`, `url` (https), `icon` (asset key or https URL), `group`
(`productivity|creative|lifestyle|developer`), `client_env` (optional env name for a pre-registered client).

## Connection (per user, inside sealed blob kind `mcp`, JSON document keyed by connection id)
- `id`: catalog id, or `custom_<8 hex>` for custom servers
- `name`, `url`, `custom: bool`
- `state`: `connected | reconnect | error`  (absence = not connected)
- `account`: optional label from the server/userinfo
- `auth`: `{ access_token, refresh_token?, expires_at?, token_endpoint, client_id, scope? }` or `null` (no-auth)
- `session_id`: last `Mcp-Session-Id` (optional, may be dropped anytime)
- `tools`: `[ { name, description, input_schema, read_only } ]`, `tools_at` (unix s)
- `connected_at` (unix s), `error`: last error code (optional)

Validation: ≤ 20 connections per user; custom `url` passes the guard; names ≤ 60 chars.

## OAuthClient (server-wide, sealed blob kind `mcp_clients`, sub `_server`)
Keyed by authorization-server issuer: `{ client_id, client_secret?, registered_at }`.

## PendingAuth (in memory or short-lived record, 10 min)
`state` → `{ sub, connection_id, code_verifier, redirect_uri, token_endpoint, client_id, resource }`, single use.

## State transitions
not connected → (connect ok) connected; connected → (refresh fails / 401 after refresh) reconnect;
connected → (remote unreachable on call) stays connected, call returns `unreachable`;
reconnect → (connect ok) connected; any → (DELETE) not connected (tokens deleted).
