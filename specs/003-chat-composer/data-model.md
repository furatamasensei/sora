# Data Model: Chat home with composer, streaming and voice mode

## Session (server `/sessions`, sealed per account; exists, extended)

| Field | Type | Rules |
|-------|------|-------|
| id | string | 1–64 chars `[A-Za-z0-9_-]` (existing `id_ok`) |
| started | u64 (unix s) | set on the first save |
| updated | u64 (unix s) | NEW, optional for old rows (missing = `started`); set on every save |
| device | string | the device that began it ("HP", "laptop", "kacamata") |
| turns | array of Turn | user words and Sora's final replies only |

Cap: the newest 50 by `updated` (fallback `started`); the session being saved always stays.

## Turn

| Field | Type | Rules |
|-------|------|-------|
| role | "user" \| "assistant" | other roles rejected (400) |
| text | string | vault placeholders saved as `[rahasia]` |

## Feedback (server `feedback` table, unsealed)

| Field | Type | Rules |
|-------|------|-------|
| who | text | HMAC-SHA256(server secret, account sub), hex; never the email |
| message | text | the reply's id (session id + turn index); unique with `who` (re-rating replaces) |
| rating | text | "up" \| "down" |
| question | text | ≤ 8,000 chars, `[rahasia]` form |
| answer | text | ≤ 16,000 chars, `[rahasia]` form |
| model | text | ≤ 200 chars |
| platform | text | "android" \| "windows" \| "macos" \| "linux" |
| time | timestamptz | server time |

## ChatMessage (app state, not stored)

| Field | Type | Rules |
|-------|------|-------|
| id | string | session id + index |
| role | user \| sora | |
| text | string | for Sora: grows while `writing` |
| state | writing \| done \| stopped \| failed | |
| activity | string | Sora's tool line while `writing` with no text |
| rating | none \| up \| down | |

## Mode (app + hub)

text (default, mic closed) ↔ voice (mic open, listen now, replies spoken). voice → text on close, conversation end
(idle after a turn) or app leaving the foreground.
