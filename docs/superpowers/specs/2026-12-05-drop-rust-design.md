# Drop Rust from the Sora app — design

Date: 2026-12-05 · Branch: `035-drop-rust`

## Intent

The app is heavy and builds take too long (`flutter run` builds the Rust hub through cargokit; 25+ min worst case,
GBs of disk). The owner wants Rust gone from this repo. Native platform code is fine.

## Decisions (owner)

1. Rewrite without Rust: Dart for logic, OS-native audio/ML where Dart is too slow (approach A).
2. **Brain on the server.** Phone and desktop chat through the Sorarin server's `POST /chat`, as the web app already
   does. No duplicate logic (constitution IV): the tool loop exists once, on the server.
3. **Signal processing stays in the app:** echo cancel, noise suppression, VAD, wake word, owner voiceprint.

## Goals

- `app/` builds with no Rust toolchain: no rinf, no cargokit, no `app/native/hub`.
- Delete `core/`, `host/`, `app/native/hub/`, `workspace-hack/`, `vendor/ort-sys`, root `Cargo.toml`/`Cargo.lock`.
- Phone and desktop keep today's features: wake word, voice turns, barge-in, Gemini Live voice, owner voiceprint,
  phone tools, desktop camera/screenshot, the browser-extension bridge.
- One engine path for phone, desktop and web where possible: today's `WebEngine`/`WebChat` become the base.

## Non-goals

- No new features. No UI redesign.
- The Sorarin server stays Rust (separate repo `../sorarin`); it only grows.

## Anti-goals

- Any AI provider call from the app (all via server, session token as key).
- A second copy of tool logic in the app.
- Pure-Dart DSP (AEC/denoise/resample in Dart): too slow; use the OS.

## Approaches considered

| | Approach | Trade-off | |
|-|-|-|-|
| A | Dart logic + OS audio/ML plugins, grow from web path | least code, plugin quality varies per OS | **picked** |
| B | Port Rust 1:1 to Dart incl. DSP | slow, CPU-heavy | rejected |
| C | Native voice pipeline per platform (Kotlin/C++) | duplicate code per OS | rejected |

Brain: server (picked) vs. porting `core/agent.rs` to Dart (rejected: duplicates the server's loop).

## Shape

### Server (`../sorarin/server`, Rust, separate PRs there)

- `services/agent.rs` today has 6 tools (agenda, todo, notes, finance read/add). Move the remaining `core` tools
  there: lists, memos, memory facts, debts, calendar, connectors (MCP), integrations (Google), attachments/page
  reading, calc, place, slash commands, rich UI prompt, sheet check, redaction.
- **Device tools round-trip:** tools that must run on the device (alarm, call, message, music, navigation, location,
  camera, screenshot, browser actions) are declared by the client in the `/chat` request
  (`device_tools: [names]`). When the model calls one, the stream emits a `device_call` event and pauses; the app
  runs it and posts the result to `POST /chat/{turn}/tool-result`; the stream continues. The same events the hub
  sends today (`ChatEvent`), so the chat UI does not change.
- STT/TTS for non-Live voice turns: server endpoints (already proxied by `core/speech.rs` through the server).

### App (`app/`, Dart + native)

- **Transport:** `chat_transport_web.dart` becomes the only `ChatTransport` (rename to `chat_transport_server.dart`),
  plus device-call handling. Delete `chat_transport_rust.dart`, `chat_bridge.dart` Rust parts, `src/bindings`.
- **Engine:** `PhoneEngine` and `DesktopEngine` keep their device parts and read audio/ML from the plugins below;
  shared state machine (wake → listen → turn → speak, barge-in from `hub/barge.rs`) is ported once into Dart
  (`features/assistant/engine/voice_loop.dart`), used by phone and desktop.
- **Gemini Live:** one Dart client (`live_web.dart` generalized with `web_socket_channel`), replacing
  `core/live.rs`, `hub/phone/live.rs` and `host/live_voice.rs`.
- **Audio I/O:** mic as 16 kHz PCM stream, speaker PCM playback. Android: `AudioRecord` with
  `VOICE_COMMUNICATION` source + `AcousticEchoCanceler`/`NoiseSuppressor`/`AutomaticGainControl`. Desktop: OS
  voice-processing where available (Windows communications mode, macOS voice processing IO); else plain capture.
- **ML (ONNX Runtime plugin, all platforms):** openWakeWord chain (`app/assets/wake/*.onnx` + classifier),
  Silero VAD, WeSpeaker voiceprint (`host/models/wespeaker_*.onnx` moves to `app/assets`). Fbank features
  (`core/voice.rs`) ported to Dart (small, per-frame FFT is fine in Dart).
- **Desktop extras:** camera via `camera` plugin family; screenshot via a small platform channel (Windows
  CopyFromScreen, Linux xdg portal, macOS ScreenCaptureKit); browser bridge = `dart:io` WebSocket server, and the
  native-messaging relay compiled with `dart compile exe`.
- **Pure logic ported to Dart only where the app needs it locally:** LAN claim arbitration (`claim.rs`, UDP),
  TLS pinning (already Dart: `core/network/pinning*.dart`), wake/stop phrases (`text.rs`).
- STT stays cloud Whisper through the server (today's default). The opt-in local whisper.cpp
  (`STT_PROVIDER=LOCAL`) is dropped.

### Repo

- Delete Rust crates and their CI steps (`android-release.yml` cargokit/rinf/rust-cache), the cargokit patch notes
  and Rust build rules in `AGENTS.md`.
- `code/` (sora CLI, parked spec 033): removed with the workspace; spec 033 stays; a Dart CLI is a future spec.
- Rust tests (~290) that cover moved logic are re-expressed as server tests (tools) or Dart tests (voice loop,
  barge-in, fbank, claim).

## Order (each step shippable)

1. Server: device-tool round-trip + move core tools (sorarin PRs).
2. App: phone + desktop use the server transport; Rust chat path removed.
3. App: Dart voice loop + audio/ML plugins; Live client unified; hub removed.
4. Repo: delete crates, CI, docs.

## Settled after builder check

- Custom native code is allowed (owner: "native is fine"). Android audio is a small in-app Kotlin platform channel
  (`AudioRecord` VOICE_COMMUNICATION + AEC/NS/AGC, `AudioTrack` playback on the same session), not a pub plugin.
  *(my call)*
- Data: the stores (lists, memos, memory, debts, finance, connectors, integrations) are already server-synced;
  `core` only caches. No data migration. Moving tools to the server reads the same server data.
- Device-call protocol *(my call)*: the server waits up to 30 s for a tool result, then feeds the model
  `"device did not answer"` and continues. A dropped stream ends the turn; no resume.
- Server changes are additive (new fields/endpoints only), so deployed app builds keep working.
- Every feature in Goals is day one, including LAN claim and the browser bridge. Phone ships first; desktop may
  trail by one step if the ONNX plugin needs per-OS work. *(my call)*
- Parity baseline *(my call)*: before deleting Rust, dump golden outputs (fbank frames, wake scores, VAD scores,
  voiceprint embeddings for a few `app/assets/onboarding` clips) and assert the Dart ports match them.

## Left to the builder

Exact plugin choices (ONNX runtime, PCM playback, desktop capture), event names/fields of the device-call
protocol, file layout inside `features/assistant/engine/`, test split.

## Server testing *(my call)*

Server changes are developed against a local Sorarin server (app pointed at it), then deployed to production;
they are additive, so no staging step.
