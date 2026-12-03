# Server contract: Sheets (sorarin, subscription group)

All bodies JSON, Bearer session token. Errors use the existing `{error, code}` shape.

## POST /integrations/sheets/open
Body `{url}` (a docs.google.com/spreadsheets link or a bare id). Registers the file as known (`origin: link`).
200 `{id, name, url, tabs:[{id, title, index}]}`
Errors: 400 `invalid_input` (not a spreadsheet link); 404 `integration_file_unreachable` (Google 403/404); 409 `integration_needs_reconnect` (grant lacks `spreadsheets`).

## GET /integrations/sheets/{id}/grid?tab=<title>&rows=<n>
Known files only. `tab` defaults to the first; `rows` defaults to 200, max 1000.
200 sheet grid (data-model.md).

## POST /integrations/sheets/{id}/batch
Body `{ops:[...]}`, run in order, stop at the first failure:
- `{op:"duplicate_tab", from, title}`
- `{op:"rename_tab", tab, title}`
- `{op:"clear", range}` (A1 with tab, e.g. `Desember 2026!A10:E40`)
- `{op:"write", range, values:[[...]]}` (USER_ENTERED)
200 `{done: n, failed: null | {index, code}}`

## PUT /integrations/sheets/{id}/cell
Body `{tab, cell, value}`. 200 `{value}` (the formatted value after Google computed it).

## Changed
- Sheets scope: `drive.file` → `spreadsheets` (install check and `TOOLS`).
- `GET /integrations`: Sheets `health: "reconnect"` when installed and the grant lacks `spreadsheets`.
- Google 403/404 on Sheets calls → 404 `integration_file_unreachable` (today: 502 `google_unavailable`).
- `GET /integrations/drive` file list also returns `origin` and `used_at`; known `link` files included.
