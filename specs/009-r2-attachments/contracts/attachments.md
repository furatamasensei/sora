# Contract: /attachments (unchanged for clients)

- `POST /attachments` — body: file bytes; `Content-Type` one of the allowed mimes; `X-Name` URL-encoded.
  201 `{"id"}` · 415 unsupported type · 400 empty · 413 over 10 MB · 503 storage unreachable/not configured.
- `GET /attachments/{id}` — 200 bytes with the stored `Content-Type` · 404 not found or another account's · 503.
- `DELETE /attachments/{id}` — 204 · 404 · 503.

New: 503 when R2 is unreachable or not configured (same plain message as other store failures).

## Server environment (new)

`R2_ACCOUNT_ID`, `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`, `R2_BUCKET` — Container App secrets mapped to env.
