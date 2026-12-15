# Data model: 035 drop Rust

No stored data changes. All stores are already on the server; the app's caches are unchanged.

## Wire entities (see contracts/chat.md)

| Entity | Fields | Rules |
|-|-|-|
| DeviceTools | `device_tools: [function spec]` | ≤ 24 specs, ≤ 24 KB, name `^[a-z_]{1,40}$`, no clash with server tools |
| DeviceCall (event) | `call.id`, `call.name`, `call.args` | last event of a turn; server keeps nothing |
| Resume (request) | `call` (echoed), `result.text`, `result.image?` | `call.name` ∈ `device_tools`; text ≤ 6000; image ≤ 1.5 MB |

## Voice loop state (app, Dart, one copy for phone + desktop)

`idle → awake (wake word or tap) → listening → (VAD end) → owner check → turn (chat or STT) → speaking → idle`;
`speaking → listening` on barge-in (owner voice over playback, from `hub/src/actors/barge.rs` rules);
`any → live` while Live voice mode is on (mic streams to the live provider; checked pipeline paused).
