# MCP connectors: Sora uses the apps ChatGPT uses

Status: draft for owner approval, 2026-12-05. GitHub project "Sora Ideas" item #1 (top priority).

## Intent

The owner wants Sora to work with the apps people already connect to ChatGPT (Notion, Slack, GitHub, Figma, ...).
ChatGPT apps are built on MCP, so one generic MCP client gives Sora all of them, and is the base for the later
Jira, Blender and Roblox ideas. Results show in Sora's own look (text plus Sora's chat cards), never Apps SDK widgets.

## Goals

- Sora connects to any remote MCP server over HTTPS (streamable HTTP, SSE fallback) with OAuth.
- A curated catalog of first-wave connectors whose endpoint was verified to work for a third-party client, plus
  "Add MCP server" with the user's own URL.
- Connected once, it works on every device of the account (phone, desktop, web), like the Google integrations.
- Sora calls connector tools by voice and chat; tools that change something go through the existing confirmed plan
  ("rencana") first.

## Non-goals (this round)

- Apps SDK UI widgets, MCP prompts/resources/sampling/elicitation.
- Local (stdio) MCP servers: Blender/Roblox come later through the desktop.
- Connectors without a usable public MCP endpoint (they are left out of the catalog, not faked).

## Anti-goals

- A connector screen that does not look like the rest of the app (see `docs/ui-style-guide.md`).
- Tokens on devices, or a connector able to reach private network addresses through our server.
- Text returned by a connector treated as instructions to Sora.

## Decided by the owner

- Approach: generic MCP client (2026-12-05 earlier session), running **on the sorarin server**: OAuth tokens per
  connector sealed server-side like the Google grant; devices call the server.
- Catalog: curated (verified endpoints only) + custom URL.
- First-wave groups: productivity (Notion, Slack, Teams, Outlook, Linear, Monday.com, HubSpot), creative (Figma, Canva,
  Adobe Express/Photoshop/Acrobat), lifestyle (Spotify, Booking.com, Expedia, Tripadvisor, Instacart), developer
  (GitHub, Vercel, Stripe, Hex, Amplitude). Each enters the catalog only if its endpoint is verified.
- UI: text + Sora cards, no Apps SDK widgets.

## Approaches considered

1. **Server-side client (picked by the owner).** Matches spec 010: the server owns grants and every external call;
   one connect for all devices; SSRF and token handling in one place. Cost: server work and one network hop.
2. Device-side client in `core`. No server change, but tokens on every device, connect again per device, and each
   device needs its own SSRF guard. Rejected.
3. Proxy only (server forwards raw MCP, device speaks MCP). Splits the protocol across two places for no gain.

## Design

### Backend (sorarin server + `core`)

- **Catalog**: server-owned list `{id, name, url, icon, group}`; `GET /connectors` returns catalog + the user's
  custom servers with state `available | connected | reconnect | error`, account label, tool count.
- **Connect (OAuth 2.1 + PKCE)**: discover protected-resource and authorization-server metadata (RFC 9728/8414),
  dynamic client registration (RFC 7591) cached per server, authorize URL returned to the app
  (`POST /connectors/{id}/connect` → `{authorize_url}`), callback on the server (`/connectors/oauth/callback`) which
  stores the sealed tokens (`accounts::save_secret`, as `google.rs` does) and ends on a page that returns to the app.
  Servers without auth connect directly. Refresh on expiry; `invalid_grant` → state `reconnect`.
- **Custom server**: `POST /connectors/custom {url, name?}`: https only, resolve and refuse private/loopback/link-local
  addresses (also on every redirect), size and time limits on every response.
- **Tools**: `tools/list` cached per connection (refreshed on connect and on `tools/list_changed`);
  `GET /connectors/tools` returns `{connector, name, description, input_schema, read_only}` for connected ones;
  `POST /connectors/{id}/call {tool, args}` runs `tools/call` and returns text content (truncated like
  `MAX_TOOL_CHARS`) plus `is_error`. `DELETE /connectors/{id}` revokes where supported and deletes tokens.
- **core**: at session start (where `installed_ids` is fetched) also fetch connector tools; offer them as
  `<connector>__<tool>`; `read_only` tools run directly through the server; every other tool is only offered through
  the confirmed plan (`check_plan`), like Google writes. Results go back to the model wrapped as untrusted data.
- Connector calls cost no quota; the model tokens are metered as today.

### Frontend (Flutter app)

- Integrations page: a "Connectors" section from `GET /connectors` (same tile grid and state chip as the Google
  tools), grouped by catalog group; an "Add MCP server" tile.
- Connector detail page: what Sora can do (tool list, marked read vs. change), account, connect / reconnect /
  disconnect. Connect opens the authorize URL in the browser and refreshes state on return (phone and desktop alike:
  unlike Google, desktop can connect).
- Add server: URL (+ optional name) form with validation errors from the server shown inline.
- Chat: connector activity labels ("Membaca Notion…") and results through the existing text, OpenUI and plan cards.
- Every string in the four ARB files; only shared looks from the style guide.

## Left to the builders

Endpoint verification per first-wave app, the DB table for connections, exact error codes, caching durations,
the return-to-app mechanism after OAuth (deep link vs. polling), MCP library choice (`rmcp` if it fits the
workspace's no-openssl rule, else a small client).
