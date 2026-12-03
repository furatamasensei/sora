# Contract: custom instructions

## Write — `PUT /settings` (existing)

```json
{"about": "Aku Donny, tinggal di Nganjuk.", "style": "Jawab singkat."}
```

- Session token only (phone/desktop). 200: the merged document. The app sends only changed keys, so other settings are
  untouched.

## Read — `GET /prefs` (see `specs/015-memory/contracts/api.md`)

Returns `about` and `style` for any signed-in device, including the glasses' device token. Missing values are `""`.

## Core behaviour

- Both non-empty → both sections in the fixed system prompt.
- One empty → only the other section.
- Both empty → no section.
- Own API keys / no account → no section.
- The read happens at the start of every turn; a failed read keeps the previous context.