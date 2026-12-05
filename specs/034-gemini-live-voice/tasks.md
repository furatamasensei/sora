# Tasks: Gemini Live voice mode on every platform

**Input**: spec.md, plan.md, research.md, data-model.md, contracts/voice-api.md
**Tests**: one small test per non-trivial unit (constitution II), run once at the PR gate by the parent.

## Phase 1: Setup

- [X] T001 Create branch `034-gemini-live-voice` in sorarin (worktree `C:\Users\donny\dev\sorarin-wt-034`) from origin/main
- [X] T002 [P] Add `GEMINI_API_KEY` to `PROVIDER_KEY_VARS` in sorarin/server/src/config/sorarin.rs and to the test isolation list in sorarin/server/src/testing.rs
- [X] T003 [P] Add `tungstenite = { version = "0.30", features = ["rustls-tls-webpki-roots"] }` and `base64` behind a `live` feature in core/Cargo.toml; enable it from app/native/hub/Cargo.toml and host/Cargo.toml; run `cargo hakari generate`

## Phase 2: Foundational (server + shared protocol)

- [X] T004 Add `system_prompt_voice()` (chat prompt with "pengguna sedang bicara, jawab lisan singkat, tanpa format") and `gemini_tools()` (functionDeclarations from `tools()`) in sorarin/server/src/services/agent.rs
- [X] T005 Implement `POST /voice/live` per contracts/voice-api.md in sorarin/server/src/http/handlers/voice.rs: session required, build prompt via `memories()` + `system_prompt_voice`, call Google `v1beta/auth_tokens` with LiveTicket config (data-model.md LiveTicket.token, LiveTicket.model), 503 `voice_unavailable` on missing key or refusal
- [X] T006 Implement `POST /voice/tool` in sorarin/server/src/http/handlers/voice.rs: validate name against `tools()`, args object, run `agent::tool`, return `{result}`
- [X] T007 Register both routes with throttles (6/min live, 30/min tool) in sorarin/server/src/routes/mod.rs and export the handler in http/handlers/mod.rs
- [X] T008 [P] Server tests in sorarin/server/tests/voice_tests.rs: token 200 with a mocked Google endpoint (base overridable like `upstream_base`), 503 without key, 401 without session, tool 422 unknown name, tool 200 `baca_todo`
- [X] T009 [P] Implement core/src/live.rs: `LiveEvent` per data-model.md (LiveEvent variants), pure `setup_msg`, `audio_msg(&[i16])`, `tool_response_msg`, `parse(&str) -> Vec<LiveEvent>`; `Session::connect(ticket)` on its own thread with `send_audio`, `send_tool_result`, `events()` receiver, `close()`; unit tests for build/parse in the same file

## Phase 3: User Story 1 - Talk by voice in the browser (P1)

**Independent test**: quickstart step 3 first sentence.

- [X] T010 [P] [US1] `fetchLiveTicket(ApiClient, tz)` in app/lib/features/assistant/data/live_token.dart returning LiveTicket or a refusal reason
- [X] T011 [P] [US1] AudioWorklet app/web/live-worklet.js: downsample input to 16 kHz PCM16, post 100 ms Int16 frames and an RMS level
- [X] T012 [P] [US1] `parseLiveMessage` + message builders mirroring core/src/live.rs in app/lib/features/assistant/engine/live_events.dart (pure Dart, shared by web), test in app/test/features/assistant/live_events_test.dart
- [X] T013 [US1] Web Live session in app/lib/features/assistant/engine/live_web.dart (package:web WebSocket, getUserMedia with echoCancellation, AudioContext 24 kHz playback queue, stop on interrupted)
- [X] T014 [US1] WebEngine voice path in app/lib/features/assistant/engine/web_engine.dart: `voice(on)` starts/stops LiveWeb, publishes SoraView listen/micLevel/speakLevel/heard/reply; web chat transport emits user/start/part/done from transcripts (app/lib/features/chat/data/chat_transport_web.dart `voice(on)`)
- [X] T015 [US1] Remove the `isWeb` early return in app/lib/features/chat/view/chat_view.dart `_startVoice`; web `ensureMic` asks getUserMedia; show l10n `voiceUnavailable` on refusal
- [X] T016 [US1] Permissions-Policy `microphone=(self)` in app/web/_headers (comment updated)
- [X] T017 [P] [US1] l10n strings `voiceUnavailable`, `voiceEnded` in app/lib/l10n/app_{id,en,ja,pt}.arb; run `flutter gen-l10n`

## Phase 4: User Story 2 - Tools while talking (P1)

**Independent test**: quickstart step 3 agenda + todo sentences.

- [X] T018 [US2] Web: on `toolCall`, POST `/voice/tool` through ApiClient for each call, send `toolResponse`, show `activity` meanwhile (app/lib/features/assistant/engine/live_web.dart)

## Phase 5: User Story 3 - Phone and desktop (P2)

**Independent test**: quickstart steps 4-6.

- [X] T019 [US3] Signals: `UiCommand::Voice` and `PhoneCommand::Voice` gain `live: Option<LiveTicket>` in app/native/hub/src/signals/mod.rs; regenerate Dart bindings (`rinf gen`)
- [X] T020 [US3] Dart: before voice-on on phone/desktop fetch the ticket and pass it (app/lib/features/chat/data/chat_transport_rust.dart); null ticket keeps the old pipeline
- [X] T021 [US3] Phone: app/native/hub/src/actors/phone/live.rs drives `sora_core::live::Session`: mic chunks after AEC → send_audio; Audio → speaker `Sink` 24 kHz; interrupted → clear queue; transcripts → chat::user/part/done; ToolCall → `/voice/tool` via net::post_json with the session token; levels into the view; wire into phone/mod.rs so VAD/STT/answer are skipped while a Live session runs
- [X] T022 [US3] Desktop: host/src/live_voice.rs same as T021 with host audio (mic 16 kHz chunks, `Aplay` 24 kHz, stop on interrupted) and chat_ev; wire into host/src/hub.rs voice on/off
- [X] T023 [US3] Fallback: Live `Closed` with an error before Ready → start the existing pipeline (phone/mod.rs, hub.rs) and log the reason
- [X] T023a [US3] Mid-session end (goAway, quota/rate refusal, network drop, max length) on every platform: stop audio, release the mic, leave voice mode, keep the chat, show l10n `voiceEnded` (live_web.dart, phone/live.rs, host/src/live_voice.rs)

## Phase 6: Polish

- [ ] T024 [P] Update app/lib/features/assistant/engine/web_engine.dart doc comment and AGENTS.md/docs note on GEMINI_API_KEY (free tier, no billing)
- [ ] T025 PR gate (parent only): `cargo test -p sora-core --lib live::`, `cargo test --test voice_tests` (sorarin server), `flutter test test/features/assistant/live_events_test.dart`, `cargo tree -i openssl-sys --target aarch64-linux-android` empty, `flutter analyze` on touched files, quickstart 1-7

## Dependencies

T001-T003 → T004-T009 → US1 (T010-T017) → US2 (T018) ; US3 (T019-T023) needs T009 + T005/T006, independent of US1.

## Parallel

- Server (T004-T008) ∥ core live.rs (T009) ∥ web worklet/parsing (T011, T012).
- US3 phone (T021) ∥ desktop (T022) after T019-T020.

## Strategy

MVP = US1 + US2 on web (the reported gap). Then US3 on phone and desktop in the same PR set, as the owner asked.
