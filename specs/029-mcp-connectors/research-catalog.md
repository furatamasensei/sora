# Research: connector catalog (T002, R4)

Verified on 2026-12-05 from a normal home connection (Indonesia), no account, no sign-up, no stored data.
For every app: the vendor's own docs gave the endpoint; a real unauthenticated MCP `initialize` POST
(`Accept: application/json, text/event-stream`, protocol `2025-06-18`) and the protected-resource (RFC 9728) and
authorization-server (RFC 8414) metadata were fetched. "DCR" means the authorization-server metadata publishes a
`registration_endpoint`; "pre-registered only" means it does not, so a client id/secret must be obtained from the
vendor (research R2: such an app stays out of the catalog until `MCP_CLIENT_<ID>` is set).

Status meanings: 401 + `WWW-Authenticate: ... resource_metadata=...` = a live remote MCP server that wants OAuth;
200 on `initialize` = a live MCP server that needs no sign-in for that call.

## Verified and usable now (no-auth or DCR)

| App | id | group | MCP URL | Auth | Verified | Evidence |
| --- | --- | --- | --- | --- | --- | --- |
| Notion | `notion` | productivity | `https://mcp.notion.com/mcp` | DCR | yes | POST 401 `Bearer realm="OAuth", resource_metadata="https://mcp.notion.com/.well-known/oauth-protected-resource/mcp", scope="default"`; PRM 200 `resource=https://mcp.notion.com/mcp`; AS 200 `authorization_endpoint=/authorize`, `token_endpoint=/token`, `registration_endpoint=/register`, PKCE `S256`, `token_endpoint_auth_methods=none` |
| Linear | `linear` | productivity | `https://mcp.linear.app/mcp` | DCR | yes | POST 401 `Bearer realm="OAuth", resource_metadata="https://mcp.linear.app/.well-known/oauth-protected-resource/mcp", scope="read write"`; PRM 200 `scopes_supported=["read","write"]`; AS 200 `registration_endpoint=https://mcp.linear.app/register`, PKCE `S256`; a read-only endpoint also exists at `/mcp/readonly` (not needed: the catalog uses the full endpoint and R5 gates writes) |
| monday.com | `monday` | productivity | `https://mcp.monday.com/mcp` | DCR | yes | POST 401 `Bearer resource_metadata="https://mcp.monday.com/.well-known/oauth-protected-resource/mcp"` (body `{"errors":["Not Authenticated"]}`); PRM 200 `authorization_servers=["https://auth.monday.com/mcp"]`; AS 200 `registration_endpoint=https://auth.monday.com/oauth_ms/oauth/register`, PKCE `S256`; docs also list an `/sse` fallback |
| Figma | `figma` | creative | `https://mcp.figma.com/mcp` | DCR | yes | POST 401 `Bearer resource_metadata="https://mcp.figma.com/.well-known/oauth-protected-resource", scope="mcp:connect", authorization_uri="https://api.figma.com/.well-known/oauth-authorization-server"`; AS 200 `registration_endpoint=https://api.figma.com/v1/oauth/mcp/register`, PKCE `S256`, `token_endpoint_auth_methods=client_secret_basic/client_secret_post` (the DCR answer carries the secret; core stores it server-side) |
| Canva | `canva` | creative | `https://mcp.canva.com/mcp` | DCR | yes | POST 401 `Bearer realm="OAuth", resource_metadata="https://mcp.canva.com/.well-known/oauth-protected-resource/mcp"`; PRM 200 (16 scopes incl. `design:content:write`); AS 200 `registration_endpoint=https://mcp.canva.com/register`, PKCE `S256` |
| Vercel | `vercel` | developer | `https://mcp.vercel.com` | DCR | yes | POST 401 `Bearer error="invalid_token", resource_metadata="https://mcp.vercel.com/.well-known/oauth-protected-resource"`; PRM 200 `resource=https://mcp.vercel.com/`, `scopes_supported=["openid"]`; AS 200 issuer `https://vercel.com`, `registration_endpoint=https://api.vercel.com/login/oauth/register`, PKCE `S256`, `offline_access` |
| Stripe | `stripe` | developer | `https://mcp.stripe.com` | DCR | yes | POST 401 `Bearer resource_metadata="https://mcp.stripe.com/.well-known/oauth-protected-resource"` (body `missing_api_key`); PRM 200 `authorization_servers=["https://access.stripe.com/mcp"]`; AS 200 `registration_endpoint=https://access.stripe.com/mcp/oauth2/register`, `token_endpoint_auth_methods=none`, PKCE `S256`; docs allow OAuth or an agent API key (catalog uses OAuth) |
| Hex | `hex` | developer | `https://app.hex.tech/mcp` | DCR | yes | POST 401 `Bearer error="unauthorized", resource_metadata="https://app.hex.tech/.well-known/oauth-protected-resource"`; PRM 200 `resource=https://app.hex.tech/mcp`, `authorization_servers=["https://auth.app.hex.tech"]`; AS 200 `registration_endpoint=https://auth.app.hex.tech/oauth2/register`, PKCE `S256` |
| Amplitude | `amplitude` | developer | `https://mcp.amplitude.com/mcp` | DCR | yes | POST 401 `Bearer realm="OAuth", resource_metadata="https://mcp.amplitude.com/.well-known/oauth-protected-resource/mcp"`; PRM 200 `scopes_supported=["all:read","all:write"]`; AS 200 `registration_endpoint=https://mcp.amplitude.com/register`, PKCE `S256`, `offline_access`; EU host `https://mcp.eu.amplitude.com/mcp` also documented |

## Excluded: verified endpoint, but no self-registration (research R2: left out until registered)

| App | MCP URL | Auth | Evidence |
| --- | --- | --- | --- |
| Slack | `https://mcp.slack.com/mcp` | pre-registered only | POST 401 `Bearer resource_metadata="https://mcp.slack.com/.well-known/oauth-protected-resource"`, body `{"error":{"code":-32001,"message":"missing_authorization_header"}}`; AS 200 issuer `https://mcp.slack.com`, `authorization_endpoint=https://slack.com/oauth/v2_user/authorize`, `token_endpoint=https://slack.com/api/oauth.v2.user.access`, **no `registration_endpoint`**; docs: "MCP clients must be backed by a registered Slack app with a fixed app ID and hardcode that app ID", "Only directory-published apps or internal apps may use MCP". Needs a Sora Slack app + review before it can be added (`MCP_CLIENT_slack`) |
| GitHub | `https://api.githubcopilot.com/mcp/` | pre-registered only | POST 401 `Bearer error="invalid_request", resource_metadata="https://api.githubcopilot.com/.well-known/oauth-protected-resource/mcp/"`; PRM 200 (scopes `repo`, `read:org`, ...); AS 200 issuer `https://github.com/login/oauth`, **no `registration_endpoint`**; docs: "you will need the OAuth App for each client (MCP host application) to be enabled". Needs a Sora GitHub OAuth App (`MCP_CLIENT_github`) |
| HubSpot | `https://mcp.hubspot.com` | pre-registered only | POST 401 `Bearer resource_metadata="https://mcp.hubspot.com/.well-known/oauth-protected-resource"` (note: `/mcp` is 404, the root is the server); AS 200 `authorization_endpoint=/oauth/authorize/user`, `token_endpoint=/oauth/v3/token`, `token_endpoint_auth_methods=client_secret_post`, **no `registration_endpoint`**; docs: "Create an MCP connector in your HubSpot account to authenticate your own agent or MCP client". Needs a Sora HubSpot app (`MCP_CLIENT_hubspot`) |
| Booking.com | `https://demandapi-mcp.booking.com/v1/sp/mcp/` | pre-registered partner credentials | POST 401 JSON-RPC `{"error":{"code":-32001,"message":"Unauthorized"}}`; docs: connect "using your affiliate ID and Demand API key", sent as `x-booking-affiliate-id` + `Authorization` headers. No OAuth server, no DCR |
| Instacart | `https://mcp.instacart.com/mcp` | pre-registered partner key | POST 200 on `initialize` (`InstacartRecipeServer`, protocol `2024-11-05`) and on `tools/list` (`create-recipe`, `create-shopping-list`); docs: "you need to pass your API key as an authorization header when connecting to the MCP server". Also both tools change something, so nothing would be readable without confirmation |

## Excluded: no usable public endpoint (or could not be verified)

| App | What exists | Why it is out |
| --- | --- | --- |
| Expedia | `expedia.com/mcp` (listed in Anthropic's connector marketplace, "Sign-in not required") | Every unauthenticated POST/GET from here got `403 Forbidden` from `AkamaiGHost` ("Access Denied ... www.expedia.com/mcp"), with a browser user agent, Origin and Referer too. Not verifiable without their allowlist → out (spec assumption: only verified entries) |
| Tripadvisor | `https://docs.terra.tripadvisor.com/mcp` | POST 200 (SSE, serverInfo `Tripadvisor Terra`), but its tools are `list-endpoints`, `get-endpoint`, `list-specs`, `search-endpoints` — a developer/API-explorer MCP, not travel content; travel data needs a Terra API key. Not a user connector → out |
| Microsoft Teams | Teams SDK MCP server you host yourself (`/mcp` on your own bot); Teams reference in Copilot Studio / Agent 365 is preview and tenant-managed | No public remote MCP endpoint → out |
| Microsoft Outlook | No official remote MCP server (only third-party MCP servers and the Graph API) | No official endpoint → out |
| Adobe Express / Photoshop / Acrobat | Adobe Express add-on *developer docs* MCP server (local dev server); no hosted capability MCP | No public remote MCP endpoint → out |
| Spotify | `mcp.spotify.com` does not resolve; Spotify's MCP exists only as a closed connector inside Claude; the Web API needs a per-user developer app | No public endpoint / pre-registered per user → out |
| Hex (EU host) | `https://app.eu.hex.tech/mcp` not probed | Not needed; the US host is verified |

## Suggested catalog entries

Groups match `data-model.md`. `icon` is the asset key the app's connector tile maps to a local logo (same style as
the Google tools' `icon`); `client_env` is `None` for all of them because all nine use DCR and need no
pre-registered client.

```rust
pub const CATALOG: [CatalogEntry; 9] = [
    CatalogEntry { id: "notion", name: "Notion", url: "https://mcp.notion.com/mcp", icon: "notion", group: "productivity", client_env: None },
    CatalogEntry { id: "linear", name: "Linear", url: "https://mcp.linear.app/mcp", icon: "linear", group: "productivity", client_env: None },
    CatalogEntry { id: "monday", name: "monday.com", url: "https://mcp.monday.com/mcp", icon: "monday", group: "productivity", client_env: None },
    CatalogEntry { id: "figma", name: "Figma", url: "https://mcp.figma.com/mcp", icon: "figma", group: "creative", client_env: None },
    CatalogEntry { id: "canva", name: "Canva", url: "https://mcp.canva.com/mcp", icon: "canva", group: "creative", client_env: None },
    CatalogEntry { id: "vercel", name: "Vercel", url: "https://mcp.vercel.com", icon: "vercel", group: "developer", client_env: None },
    CatalogEntry { id: "stripe", name: "Stripe", url: "https://mcp.stripe.com", icon: "stripe", group: "developer", client_env: None },
    CatalogEntry { id: "hex", name: "Hex", url: "https://app.hex.tech/mcp", icon: "hex", group: "developer", client_env: None },
    CatalogEntry { id: "amplitude", name: "Amplitude", url: "https://mcp.amplitude.com/mcp", icon: "amplitude", group: "developer", client_env: None },
];
```

Slack, GitHub, HubSpot, Booking.com and Instacart are left out of the literal on purpose (spec assumption and
research R2): each becomes an entry with `client_env: Some("MCP_CLIENT_<id>")` only after Sora's client is
registered with that vendor. Expedia is left out until its endpoint answers an unauthenticated request from our
server; Teams, Outlook, Adobe Express/Photoshop/Acrobat, Spotify and Tripadvisor have no usable public remote MCP
endpoint.
