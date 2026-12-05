# Implementation Plan: Drop Rust from the Sora app

**Branch**: `035-drop-rust` | **Date**: 2026-12-05 | **Spec**: [spec.md](spec.md)
**Input**: Feature specification from `specs/035-drop-rust/spec.md`; design `docs/superpowers/specs/2026-12-05-drop-rust-design.md`

## Summary

Remove every Rust crate from this repo. The brain (tool loop, ~13k lines of `core`) moves to the Sorarin server's
`POST /chat`, extended with a stateless `device_call` round-trip for tools that must run on the device. The app keeps
signal processing on the device: Android audio through `record` with the OS echo canceller / noise suppressor, wake word / VAD / voiceprint through an ONNX Runtime plugin, and one Dart voice loop and one Dart
Gemini Live client shared by phone and desktop. Phone ships first; desktop follows.

## Technical Context

**Language/Version**: Dart (app's current SDK, Flutter stable), Kotlin (Android), Rust stays only in `../sorarin`
**Primary Dependencies**: see research.md (ONNX runtime plugin, PCM playback, `web_socket_channel`, desktop camera/screenshot)
**Storage**: none new; server stores unchanged
**Testing**: `flutter test` (affected files), server `cargo test --test web_chat_tests`
**Target Platform**: Android arm64 first; Windows, Linux, macOS next; web unchanged
**Project Type**: mobile + desktop app with a separate API server repo
**Performance Goals**: wake → listening under today's latency on the test phone; voice loop per 80 ms frame < 20 ms CPU
**Constraints**: no AI provider calls from the app; no stored turn state on the server; 8 GB / 4-thread dev laptop
**Scale/Scope**: ~21k Rust lines removed (core 12.9k, host 4.5k, hub 2.2k, code 1.5k); ~34 Dart files touch rinf

## Constitution Check

| Principle | Status |
|-|-|
| I. Evidence | Build time and APK size measured before/after (SC-001/002) on the laptop and test phone. |
| II. Smallest change | Grows the existing web path (`WebChat`, `live_web.dart`) instead of new transports. Deletes more than it adds. |
| III. Privacy | Owner voice check stays on device before STT; Live exception unchanged; no keys in the app. Pass. |
| IV. One codebase | **Bent, amended.** The principle names "the Rust core (`core`)" as the shared layer. New text: shared logic lives in the server (brain, tools) and in shared Dart (`features/assistant/engine/`); device folders hold only device code. MAJOR bump to 3.0.0 in this change. Removing `core` *reduces* duplication (server and core had two tool loops). |
| V. Plain Indonesian | New activity words and device-tool failures use the app's existing l10n strings. Pass. |
| Build constraints | Cargokit/arm64/`workspace-hack` rules become obsolete; constitution and `AGENTS.md` updated. |

Re-check after Phase 1: contract keeps one tool-schema copy (server); voice loop is one Dart file set. Pass.

## Project Structure

### Documentation

```text
specs/035-drop-rust/
├── plan.md  research.md  data-model.md  quickstart.md
├── contracts/chat.md
└── tasks.md            # /speckit-tasks
```

### Source code

```text
../sorarin/server/src/
├── http/handlers/chat.rs      # device_tools, resume, device_call event, activity words
└── services/agent.rs          # + moved core tools (lists, memos, memory, debts, connectors, integrations,
                               #   attachments/page, calc, place, slash, rich UI, check, redact) + device tool schemas

app/lib/features/
├── chat/data/chat_transport_server.dart   # from chat_transport_web.dart, + device_call handling; only transport
├── assistant/engine/
│   ├── voice_loop.dart        # shared wake→listen→turn→speak + barge-in (port of hub phone/mod.rs + barge.rs)
│   ├── live_client.dart       # from live_web.dart, all platforms
│   ├── audio_io.dart          # mic/speaker interface; Android channel, desktop plugin
│   ├── wake.dart  vad.dart  voiceprint.dart  fbank.dart   # ONNX wrappers + Dart fbank (port of core/voice.rs)
│   ├── phone_engine.dart  desktop_engine.dart  web_engine.dart   # device parts only
│   └── device_tools.dart      # runs a device_call: phone_tools/*, camera, screen, browser
├── assistant/phone_tools/     # unchanged tool runners
└── desktop/                   # browser bridge (dart:io WebSocket), screenshot channel, LAN claim (UDP)
app/assets/models/                  # wespeaker, wake, silero onnx

deleted: core/ host/ code/ app/native/ workspace-hack/ vendor/ort-sys Cargo.toml Cargo.lock .cargo/
         app/lib/src/bindings/ chat_transport_rust.dart; rinf from pubspec; Rust steps in android-release.yml
```

**Structure Decision**: existing feature-folder layout in `app/lib/features`; server changes in the sorarin repo
(separate branch/PR there, deployed to production before the app's phone step).

## Phases

1. **Server** (sorarin): device-call contract + move tools. Additive; deploy.
2. **Phone chat**: server transport on phone/desktop; drop Rust chat path (Story 1).
3. **Phone voice**: `record` + `flutter_soloud` audio, ONNX wrappers, voice loop, Live client; drop hub (Story 2).
4. **Repo cleanup**: delete crates, rinf, CI steps; amend constitution + AGENTS.md (Story 3).
5. **Desktop**: audio plugin, camera, screenshot, browser bridge, LAN claim (Story 4).

## Complexity Tracking

| Violation | Why Needed | Simpler Alternative Rejected Because |
|-|-|-|
| Constitution IV text rewritten | its wording names the Rust core, which this feature deletes | keeping Rust contradicts the owner's decision |
