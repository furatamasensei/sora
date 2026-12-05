# Contract: /connectors API (sorarin server)

All routes need the session bearer token (same middleware as `/integrations`). JSON bodies. Errors:
`{ "error": "<code>" }` with the HTTP status below; the app maps codes to plain l10n text, never shows them.

## GET /connectors
200
```json
{
  "connectors": [
    {
      "id": "notion", "name": "Notion", "group": "productivity", "icon": "notion",
      "custom": false, "url": null,
      "state": "available",            // available | connected | reconnect | error
      "account": null,                 // e.g. "Donny's workspace" when connected
      "tools": 0,                      // number of tools when connected
      "connected_at": null             // unix seconds
    }
  ]
}
```
Catalog entries first (catalog order), then the user's custom servers (`custom: true`, `url` set, `group: "custom"`).

## GET /connectors/{id}
200: the item above plus
```json
{ "actions": [ { "name": "search", "title": "Search pages", "description": "…", "read_only": true } ] }
```
`actions` empty when not connected. 404 `not_found`.

## POST /connectors/{id}/connect
200 `{ "authorize_url": "https://…" }` → app opens it in the browser.
200 `{ "connected": true }` → server needs no auth; connected now.
502 `unreachable` (remote did not answer), 422 `not_mcp`, 409 `limit` (20 connections), 404 `not_found`.

## GET /connectors/oauth/begin?state  (browser, no bearer)
`authorize_url` from `/connect` points here. Sets the HttpOnly cookie `sora_mcp_oauth` bound to this state and
redirects (302) to the provider's sign-in page. Unknown, expired or already-begun state → HTML "Tautan kedaluwarsa…".
This binds the sign-in to the browser that started it (login-CSRF protection).

## GET /connectors/oauth/callback?code&state  (browser, no bearer)
Requires the `sora_mcp_oauth` cookie set by `/begin` for this state; without it → "Tautan kedaluwarsa…".
Storage failure → "Gagal menyimpan, coba hubungkan lagi dari Sora".
Exchanges the code, stores the connection, fetches tools, returns an HTML page "Selesai, kembali ke Sora" that
tries `sora://connectors/done`. Bad/expired state → HTML "Tautan kedaluwarsa, coba hubungkan lagi dari Sora".
User denied (`error=access_denied`) → HTML "Dibatalkan" and nothing stored.

## POST /connectors/custom
Body `{ "url": "https://…", "name": "optional" }`.
200 = the new item (state `available`, then the app calls `/connect`).
422 `insecure_url` (not https or malformed), 422 `private_address`, 422 `not_mcp`, 502 `unreachable`,
409 `limit`, 409 `exists` (same url already added).

## DELETE /connectors/{id}
204. Deletes tokens and tools (revokes at the server if it offers `revocation_endpoint`). For custom servers also
removes the entry. 404 `not_found`.

## GET /connectors/tools  (core, at session start)
200
```json
{ "tools": [ { "connector": "notion", "connector_name": "Notion", "name": "search",
  "description": "…", "input_schema": { "type": "object" }, "read_only": true } ] }
```
Only `connected` connections. Max 100 tools.

## POST /connectors/{id}/call  (core)
Body `{ "tool": "search", "args": { … } }`.
200 `{ "text": "…", "is_error": false }` (text content joined, truncated to 12 000 chars with "…[dipotong]").
409 `needs_reconnect` (state set to reconnect), 502 `unreachable`, 504 `timeout`, 404 `not_found`,
422 `unknown_tool`.

## Activity codes (core → app chat)
`activity.connector.read` and `activity.connector.write` with argument = connector display name, rendered as
"Membaca {name}…" / "Mengubah {name}…" (l10n `chatActivityConnectorRead`, `chatActivityConnectorWrite`).
