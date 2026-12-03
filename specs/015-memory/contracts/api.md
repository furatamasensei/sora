# Contract: memory API

All routes sit behind `app_caller` + `app_subscription`, like `/memos`.

## GET /memories

Auth: Bearer session token (phone/desktop) or device token (glasses).

200: the account's facts, `{}` when none.

```json
{"f1": {"text": "namanya Donny", "created": 1795000000}}
```

## PUT /memories

Body: an object of `{id: fact | null}`; `null` forgets.

```json
{"f1": {"text": "namanya Donny, dipanggil Don", "created": 1795000000}, "f2": null}
```

- 200: the merged map (same shape as GET).
- 400 `invalid_json`: body is not a JSON object.
- 400 `invalid_memory`: an id or a fact is malformed (see data-model).
- 401: no token.

## GET /prefs

Auth: Bearer session token or device token.

200:

```json
{"about": "Aku Donny, tinggal di Nganjuk.", "style": "Jawab singkat.",
 "remember": false, "facts": {"f1": {"text": "suka kopi", "created": 1}}}
```

Defaults for a fresh account: `""`, `""`, `true`, `{}`. The instructions and switch are written through the existing
`PUT /settings` (merge per key), which stays session-only.