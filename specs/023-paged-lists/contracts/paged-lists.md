# Contract: paged lists

Every paged route answers `{ "items": [...], "next_cursor": string | null }`. `next_cursor` is null at the end.
`limit` defaults to 30 and is clamped to 1..100; a missing or unreadable `cursor` starts from the first page (never
an error). A page is ordered newest first; a cursor is the position of the last row read, so a row written while the
user pages never repeats or hides another.

## GET /sessions/page

Query: `limit`, `cursor`, `archived` (1 = archived only, 0 or absent = the drawer's active talks).

```json
{
  "items": [
    {"id": "sora-18f…", "title": "Cari Kafe", "updated": 1793000000, "device": "HP", "archived": false}
  ],
  "next_cursor": "1793000000|sora-18f…"
}
```

- Title: Sora's own title, else the first thing the user said; longer than 60 characters is trimmed to 59 + `…`.
- A talk with no user turn is left out (nothing to show).
- No `turns` in the items: the list never carries a talk's history.
- 200 with an empty list for an account with nothing stored.

## GET /sessions/{id}/page

Query: `limit`, `cursor` (the number of turns already read from the newest end).

```json
{"items": [{"role": "user", "text": "tadi kamu bilang apa?"}, {"role": "assistant", "text": "…"}], "next_cursor": "40"}
```

- The items are in chronological order inside the page; pages run from the newest turn backwards.
- 404 `not_found` for a talk that does not exist.

## GET /automations/runs/page

Query: `limit`, `cursor` (`at|id`).

```json
{"items": [{"id": "…", "automation_id": "a-…", "name": "Ringkasan pagi", "at": 1793000000, "status": "ok", "summary": "…"}],
 "next_cursor": "1793000000|…"}
```

- The whole history, not only the newest 20 (`GET /automations/runs` keeps that shape for older apps).

## Unchanged

`GET /sessions` still answers `{id: {started, device, turns: [{role, text}]}}`; the Rust core reads it whole.
`GET /automations/runs` still answers `{"runs": [...]}` with the newest 20.
