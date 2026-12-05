# Tasks: Drop Rust from the Sora app

**Input**: `specs/035-drop-rust/` (plan.md, spec.md, research.md, data-model.md, contracts/chat.md, quickstart.md)
**Tests**: one small test per new non-trivial logic (constitution II); no full suites.
Server paths are in the sibling repo `../sorarin` (its own branch `035-device-tools` and PR).

## Phase 1: Setup

- [X] T001 Record baselines before any deletion: arm64 release APK size and an incremental `flutter run` time after a Dart-only edit, written to specs/035-drop-rust/baseline.md
- [X] T002 Create branch `035-device-tools` in ../sorarin from its main
- [X] T002a Amend .specify/memory/constitution.md to 3.0.0 before any code: Principle IV shared layer = server + shared Dart (`features/assistant/engine/`); drop cargokit/workspace-hack build constraints

## Phase 2: Foundational (server contract — blocks US1, US2, US4)

- [X] T003 Add `device_tools: Vec<String>` and `resume: Option<Resume>` (`call{id,name,args}`, `result{text,image?}`) to `Ask` with the limits of data-model.md `Resume.result.text`, `Resume.result.image`, `Resume.call.name` in ../sorarin/server/src/http/handlers/chat.rs
- [X] T004 Validate data-model.md `DeviceTools.device_tools` (count, size, name pattern, no clash with `agent::tools()` names) and append them to the tools offered to the model in ../sorarin/server/src/services/agent.rs; the app sends the specs (`PhoneTools.specs`)
- [X] T005 Make `agent::run` return `Outcome::Device(call)` when the model calls a declared device tool, and rebuild messages from `resume` (assistant tool_call + tool result, image as image_url content) in ../sorarin/server/src/services/agent.rs
- [X] T006 Emit the `device_call` event (data-model.md `DeviceCall.call`) as the turn's last frame and map device activity words in ../sorarin/server/src/http/handlers/chat.rs
- [X] T007 Tests: device_call ends a turn; resume continues to `done`; undeclared resume name → 400; old body unchanged, in ../sorarin/server/tests/web_chat_tests.rs

## Phase 3: User Story 1 — phone chat and tools via the server brain (P1) 🎯 MVP

**Goal**: phone/desktop chat answered by `/chat`; device tools run on the phone.
**Independent test**: quickstart.md manual steps 1–2 on the phone.

- [X] T008 [P] [US1] Move lists/memos/memory/debts tools and the finance/agenda features the server's 6 tools lack from core/src/{lists,memos,memory,debts,finance,calendar}.rs into ../sorarin/server/src/services/agent.rs (server stores already hold the data)
- [X] T009 [P] [US1] Move connectors (MCP) and Google integrations (gmail_send, sheets_*, docs_create, forms_create, c_* connector tools) from core/src/{connectors,integrations}.rs into ../sorarin/server/src/services/agent.rs
- [X] T010 [P] [US1] Move cari_web, baca_halaman, attachments, hitung (core/src/calc.rs), cari_tempat (core/src/place.rs), redact, rich UI prompt, sheet check and slash commands into ../sorarin/server/src/services/agent.rs (+ prompt text in `system_prompt_chat`)
- [X] T011 [US1] Activity words for every moved tool in ../sorarin/server/src/http/handlers/chat.rs `activity` and matching keys in app/lib/l10n/native_text.dart
- [X] T012 [US1] Port server tests for moved logic (calc, redact, slash, tool dispatch) from core/src/*.rs `#[test]`s to ../sorarin/server/tests/agent_tools_tests.rs
- [ ] T013 [US1] Open the sorarin PR, merge when green, deploy to production
- [X] T014 [US1] Rename app/lib/features/chat/data/chat_transport_web.dart → chat_transport_server.dart; send `device_tools` (per platform list) and handle `device_call` by running the tool and re-posting with `resume`
- [X] T015 [US1] Create app/lib/features/assistant/engine/device_tools.dart: maps a device_call to phone_tools/* runners (and later camera/screen/browser), returns `{text, image?}`
- [X] T016 [US1] Point createChatTransport on phone and desktop to the server transport; delete app/lib/features/chat/data/chat_transport_rust.dart and Rust parts of chat_bridge.dart; update app/lib/features/chat/bloc/chat_cubit.dart
- [X] T017 [US1] Test device_call → resume round-trip with a fake ApiClient in app/test/features/chat/chat_transport_server_test.dart
- [X] T017a [US1] Send `surface` (`phone`/`desktop`/`web`) in the `/chat` body from app/lib/features/chat/data/chat_transport_server.dart (server picks the prompt by it)
- [ ] T017b [US1] Attachments on the phone chat: `/chat` accepts an attachment id (uploaded through the existing server attachments endpoint) and the server reads it like core/src/attachments.rs; app sends it from `ServerChat.send(attachment:)`
- [ ] T017c [US1] Chat titles: the server names a new talk (cheap model call inside the metered agent) and returns a `title` event; `ServerChat` forwards it as the Rust hub did

## Phase 4: User Story 2 — phone voice without Rust (P1)

**Goal**: wake word, AEC/NS, VAD, voiceprint, barge-in, Live voice on the phone in Dart + plugins.
**Independent test**: quickstart.md manual steps 3–5.

- [X] T018 [US2] Add `flutter_onnxruntime`, `record`, `flutter_soloud`, `web_socket_channel` to app/pubspec.yaml; ProGuard keep `ai.onnxruntime` in app/android/app/proguard-rules.pro; move host/models/wespeaker_*.onnx and app/assets/wake/*.onnx to app/assets/models/
- [X] T019 [P] [US2] app/lib/features/assistant/engine/audio_io.dart: 16 kHz PCM16 mic via `record` (voiceCommunication, echoCancel/noiseSuppress/autoGain) and PCM playback via `flutter_soloud` buffer stream with speak level and stop/flush
- [X] T020 [P] [US2] app/lib/features/assistant/engine/fbank.dart: port of core/src/voice.rs fbank + test in app/test/features/assistant/fbank_test.dart
- [X] T021 [P] [US2] app/lib/features/assistant/engine/wake.dart (openWakeWord chain, logic of host/src/wake.rs) and vad.dart (Silero v6 with state, host/src/silero.rs) on flutter_onnxruntime
- [X] T022 [P] [US2] app/lib/features/assistant/engine/voiceprint.dart: WeSpeaker embedding + owner match (core/src/voice.rs thresholds)
- [X] T023 [US2] app/lib/features/assistant/engine/voice_loop.dart: state machine of data-model.md "Voice loop state", ported from app/native/hub/src/actors/phone/mod.rs and barge.rs; owner voice check (voiceprint.dart) MUST pass before any audio goes to STT, cut-ins included (constitution III); STT via the server speech endpoint (core/src/speech.rs request shape); wake/stop phrases from core/src/text.rs
- [X] T023a [US2] LAN claim over UDP (core/src/claim.rs), shared by phone and desktop, in app/lib/features/assistant/engine/lan_claim.dart + test in app/test/features/assistant/lan_claim_test.dart
- [X] T024 [US2] Test barge-in and wake-phrase matching (ported barge.rs/text.rs tests) in app/test/features/assistant/voice_loop_test.dart
- [X] T025 [US2] app/lib/features/assistant/engine/live_client.dart: generalise live_web.dart onto web_socket_channel + audio_io; web_engine.dart uses it too
- [X] T026 [US2] Rewire app/lib/features/assistant/engine/phone_engine.dart, assist_bridge.dart, app/lib/features/assistant/bloc/engine_cubit.dart and app/lib/main.dart off rinf signals onto voice_loop/live_client
- [ ] T027 [US2] Owner checks the phone with `flutter run -d <phone>` (hot reload) against quickstart.md steps 1–5

## Phase 5: User Story 3 — no Rust in the repo (P2)

**Goal**: build with Flutter only. **Independent test**: `rg --files -g '*.rs' -g 'Cargo.toml'` is empty; phone builds.

- [X] T028 [US3] Remove rinf from app/pubspec.yaml; delete app/native/, app/lib/src/bindings/, cargokit references in app/android Gradle files
- [ ] T029 [US3] Delete core/, host/, code/, workspace-hack/, vendor/ort-sys/, Cargo.toml, Cargo.lock, .cargo/, .config/hakari.toml
- [ ] T030 [US3] Remove Rust/cargokit/rinf steps from .github/workflows/android-release.yml; run it with tools/ci-local/ until `CI-LOCAL: PASS`
- [X] T032 [US3] Remove Rust build rules from AGENTS.md and README.md; keep the Flutter rules
- [ ] T033 [US3] Measure APK size and incremental build time vs specs/035-drop-rust/baseline.md (SC-001, SC-002)

## Phase 6: User Story 4 — desktop parity (P3)

**Goal**: desktop wake, voice, camera, screenshot, browser bridge, LAN claim. **Independent test**: spec US4 scenarios on Windows.

- [ ] T034 [US4] Desktop echo cancel decision (research.md "Mic"): measure echo with `record` on Windows; if needed add a native AEC module under app/windows/runner/ and app/linux/, documented in research.md
- [X] T035 [P] [US4] Camera via `camera_desktop` for lihat_kamera/ambil_foto in app/lib/features/desktop/camera.dart
- [X] T036 [P] [US4] Screenshot platform channel (Windows CopyFromScreen, macOS ScreenCaptureKit, Linux xdg portal) in app/lib/features/desktop/screenshot.dart + app/{windows,macos,linux}/runner
- [X] T037 [P] [US4] Browser bridge: dart:io WebSocket server (host/src/browser.rs) in app/lib/features/desktop/browser_bridge.dart and native-messaging relay app/tool/sorarin_bridge.dart (`dart compile exe`)
- [ ] T039 [US4] Rewire app/lib/features/assistant/engine/desktop_engine.dart onto voice_loop, live_client, device_tools

## Phase 7: Polish

- [ ] T039a With no wake model on the device, voice still starts from the orb tap and the wake word is reported missing (voice_loop.dart)
- [ ] T040 `flutter analyze`; run only the tests touched above; `git diff --check`
- [X] T041 Update docs/reset-state.md and docs mentioning Rust/hub

## Dependencies

- Phase 2 → US1 server tasks (T008–T013) → app US1 (T014–T017).
- US2 needs T014–T016 (voice turns post through the server transport).
- US3 needs US1 + US2 (phone off rinf). US4 needs US3 for the hub deletion but its tasks T035–T037 can start after T015.
- Phone release after US3; desktop release after US4.

## Parallel examples

- US1: T008, T009, T010 (separate core sources, one server file: merge in order T008 → T009 → T010 if conflicts).
- US2: T019, T020, T021, T022 (separate Dart files).
- US4: T035, T036, T037.

## Implementation strategy

MVP = Phase 2 + US1 (phone chat via server, Rust voice still in place). Then US2, then US3 ships the Rust-free
phone. US4 brings desktop.
