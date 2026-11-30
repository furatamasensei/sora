# Contract: `sora/assist` method channel (Kotlin session ⇄ Dart)

## Kotlin → Dart
- `start` `{jpeg: Uint8List?, text: String, url: String?}` — a session opened (gesture). Dart sends
  `PhoneCommandAssist(on: true)` and `AssistScreen` (binary = jpeg, text, url) to Rust. Returns `true` when Sora is
  signed in and running, `false` otherwise (the card then shows the note).
- `stop` `{}` — the card closed. Dart sends `PhoneCommandAssist(on: false)`.

## Dart → Kotlin
- `view` `{state, heard, reply, note}` — sent on every `PhoneView` change while a session is open (see
  data-model.md CardView). The card renders it.
- `close` `{}` — Sora ended the conversation ("makasih"); the session hides the card.

## Rust signals (hub)
- `PhoneCommand::Assist { on: bool }`
- `AssistScreen { text: String, url: String }` + binary JPEG (empty = none)

# Contract: core tool `baca_halaman`
- Args: `{"url": "https://…"}`; result: `{"judul": "...", "teks": "..."}` (teks ≤ 12,000 chars) or an ERROR text for
  non-http(s) links, failures, or non-HTML content.
