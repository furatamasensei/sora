# Data model: the web turn

## `POST /chat` request

```json
{
  "text": "apa to-do aku minggu ini?",
  "history": [
    {"role": "user", "content": "halo"},
    {"role": "assistant", "content": "Hai! Ada yang bisa aku bantu?"}
  ],
  "tz": 420
}
```

| Field | Rule |
| --- | --- |
| `text` | trimmed, 1–4000 characters |
| `history` | read whole until the talk passes 400k tokens (the app then summarizes the older turns and sends `summary`); every `role` is `user` or `assistant`, every `content` ≤ 4000 characters |
| `summary` | the older turns as one summary (`/chat/compact`), ≤ 20000 characters, placed where they were |
| `tz` | seconds east of UTC, as the browser knows them (default 0) |

## `POST /chat` response (SSE, one body)

```
data: {"kind":"start","id":1}

data: {"kind":"activity","id":1,"text":"activity.lists"}

data: {"kind":"part","id":1,"text":"Dua to-do, keduanya belum selesai."}

data: {"kind":"done","id":1,"text":"Dua to-do, keduanya belum selesai."}
```

A failed turn ends `{"kind":"failed","id":1,"text":"error.chatFailed"}`. The kinds and their meaning are the hub's
own (`specs/003-chat-composer/contracts/chat-signals.md`), so the page needs no second model. `activity.*` is the code
`native_text.dart` already renders.

## What the server reads for a turn

| Document (`accounts::load`) | Used for |
| --- | --- |
| `settings` | `about` (what Sora remembers), `style` (how to answer), `remember` |
| `memories` | the kept facts, joined as text, only when `remember` is on |
| `agenda`, `notes`, `memos`, `finance` | the tools |

## Refusals

`402 subscription_inactive` / `402 quota_exceeded` in the proxy's existing shape (`error`, `code`, `kode`, `reset`),
`400 invalid_chat`, `401 unauthorized`. Nothing is written and no provider is called for a refused turn.