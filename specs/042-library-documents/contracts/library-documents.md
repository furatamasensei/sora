# Contract: GET /library?kind=document

Auth: the account session (same as `/library`).

Query: `limit` (1-100, default 30), `cursor` (the previous page's `next_cursor`), `kind=document`.

200:
```json
{
  "items": [
    {"id": "1AbC", "tool": "sheets", "name": "Anggaran Desember", "url": "https://docs.google.com/spreadsheets/d/1AbC/edit", "created": 1765500000}
  ],
  "next_cursor": "1765400000:1XyZ"
}
```
- Newest first. `next_cursor` is null on the last page.
- No grant, or no Sora-made files: `{"items": [], "next_cursor": null}`.
- Unknown `kind`: 400 `invalid_kind` (message lists image, presentation, document).
