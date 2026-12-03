# Contract: archived stored sessions

## Shape

```json
{
  "id": {
    "started": 1764700000,
    "updated": 1764700300,
    "device": "HP",
    "title": "Cari Kafe",
    "turns": [{ "role": "user", "text": "cari kafe" }],
    "archived": true
  }
}
```

`archived` is optional and boolean. Absent or false means an active conversation.

## Server

- GET /sessions returns every stored session, archived included.
- PUT /sessions accepts an `archived` boolean as an optional fourth/fifth field; the exact-key validation
  counts it.
- PUT /sessions {id: null} deletes the session.

## Core

- `sesi_lama` reads every stored session, archived included.
- `save()` performs a read-modify-write: a stored `archived: true` is copied onto the new object, so continuing
  an archived talk neither unarchives it nor drops the flag.
- `stale()` prunes by last activity only; `archived` neither protects nor penalizes a session.

## App

- `SessionsRepository.setArchived(id, bool)` GETs the map, copies the raw session and PUTs it back.
- `SessionsRepository.delete(id)` PUTs `{id: null}`.
