# Contract: server API changes

## `GET /sessions` (exists)

Returns `{id: {started, updated?, device, turns: [{role, text}]}}`. The app lists them ordered by
`updated` (fallback `started`), newest first; title = first `user` turn trimmed to 60 chars.

## `PUT /sessions` (exists, extended)

Body `{id: session | null}`; `session` may carry `updated` (u64). Validation as today plus `updated` optional u64.

## `POST /feedback` (new)

Auth: the account session token (same middleware as other routes).

Request:

```json
{"message": "sora-1a2b_7", "rating": "down", "question": "…", "answer": "…", "model": "anthropic/claude-haiku-5.5", "platform": "android"}
```

- `message`: 1–128 chars `[A-Za-z0-9_-]`; `rating`: `up` | `down`; `question` ≤ 8,000 chars; `answer` ≤ 16,000
  chars; `model` ≤ 200; `platform` one of `android`, `windows`, `macos`, `linux`.
- Stored unsealed with `who = HMAC-SHA256(FEEDBACK_SECRET or the server's sealing key, sub)` and server time;
  the same `(who, message)` replaces the earlier rating.

Responses: `200 {}`; `400 {"error": "…"}` on a bad field; `401` without a session.
