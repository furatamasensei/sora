# Server contract (session or device auth, as the other integration routes)

- `POST /integrations/forms/install`, `DELETE /integrations/forms` — like the other tools; scope `drive.file`.
- `POST /integrations/picker` → `{url}`: a one-time page URL for this account. 409 `not_installed` when none of drive/docs/sheets/forms is installed.
- `GET /integrations/picker/{nonce}` → HTML page running Google Picker (no auth: the nonce is the auth).
- `POST /integrations/picker/{nonce}` body `{files:[{id,name,url,mimeType}]}` → `{files:[{id,name,url,tool}]}`; records each with `origin: "picked"`; the nonce is spent.
- `POST /integrations/forms` body `{title, description?, quiz?, items:[FormItem]}` → `{id, name, url, edit_url}`.
- `POST /integrations/forms/{id}/edit` body `{ops:[FormEdit]}` → `{ok, url, edit_url}`. 404 `unknown_file` for a form Sora does not know.
- `GET /integrations/forms/{id}` → FormSummary (responses included).
