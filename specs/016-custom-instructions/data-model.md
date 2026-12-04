# Data Model: Custom Instructions

## Server — `settings` (existing document)

| Key | Type | Notes |
|---|---|---|
| `about` | string | "Tentang kamu"; empty removes the key's meaning in the prompt |
| `style` | string | "Cara Sora menjawab" |

Written with `PUT /settings` (merge per top-level key, session token only). No migration.

## Wire — `GET /prefs`

```json
{"about": "Aku Rina, tinggal di Sukamaju.", "style": "Jawab singkat.", "remember": true, "facts": {}}
```

Missing or non-string values come back as `""`.

## Core — `memory::Context`

`about: String` and `style: String`, trimmed. Rendered as:

```
Tentang pengguna (katanya sendiri): <about>
Cara menjawab yang pengguna minta: <style>
```

only when non-empty and only when signed in to the account. Both may appear; neither replaces the other.

## App — `InstructionsState`

`{about, style, saved, message}`. `saved` is false from a keystroke until the PUT succeeds; `message` carries the plain
failure text. The repository keeps `MemoryPrefs` as its snapshot so the page opens with the account's text.