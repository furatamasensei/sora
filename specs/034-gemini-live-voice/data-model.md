# Data model

No stored entities. In-flight values:

- **LiveTicket** `{token: String, model: String}` — from `/voice/live`; single use, expires in ~2 min if unused.
- **LiveEvent** (core + Dart mirror): `Ready` | `Audio(Vec<i16>)` 24 kHz | `Heard(String)` partial input transcript |
  `Said(String)` partial output transcript | `Interrupted` | `TurnDone` | `ToolCall{id, name, args}` | `Closed(reason)`.
- **Session states**: connecting → ready (listening) → speaking ⇄ listening → working (tool) → listening … → closed.
  Mapped to `SoraView.listen` / `activity` exactly as the current voice mode uses them.
