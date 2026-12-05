# Implementation Plan: Gemini Live voice mode on every platform

**Branch**: `034-web-voice-live` (sora), `034-gemini-live-voice` (sorarin) | **Date**: 2026-12-05 | **Spec**: [spec.md](spec.md)

## Summary

Voice mode on web, phone and desktop runs one Gemini Live speech-to-speech session. The Sorarin server keeps
`GEMINI_API_KEY`, mints a single-use ephemeral token locked to the model, voice, Sora's system prompt and her six chat
tools, and runs tool calls for the signed-in owner. Clients open the Live WebSocket themselves: the browser from Dart
(`package:web`), phone and desktop from one shared Rust module in `core` that the Android hub and the desktop host both
drive with their existing 16 kHz mic and 24 kHz speaker.

## Technical Context

**Language/Version**: Rust (server, core, host, hub), Dart/Flutter (app)
**Primary Dependencies**: server: laravel-rs and its HTTP client as `byok`/`agent` use it; core: `tungstenite` 0.30
with `rustls-tls-webpki-roots` (sync, no openssl), `base64`, `serde_json`; app web: `package:web` (already transitive),
an AudioWorklet module in `app/web/`
**Storage**: none new (tool calls use the existing stores through `agent::tool`)
**Testing**: `cargo test -p sorarin-server --test voice_tests`, `cargo test -p sora-core --lib live::`,
`flutter test test/features/assistant/live_events_test.dart`
**Target Platform**: Chrome/Edge (web), Android arm64 (phone), Windows (desktop)
**Project Type**: mobile + desktop + web app with an API server
**Performance Goals**: SC-001 under 3 s to listening, SC-002 under 2 s to first audio
**Constraints**: free-tier Gemini Live (rate limits, session length); no openssl in `workspace-hack`; key never leaves
the server; mic only while voice mode is on
**Scale/Scope**: one-owner trial; 2 server routes, 1 core module, 3 client integrations

## Constitution Check

| Principle | Status |
|-----------|--------|
| I. Evidence | SC-003 comparison is measured (20 sentences, both pipelines) before any conclusion. |
| II. Smallest change | Reuses `agent::system_prompt_chat` (plus a voice line), `agent::tools()`, `agent::tool`, the hub's mic/speaker queues, `ChatEvent`/`SoraView`. One shared Live module for phone + desktop. |
| III. Privacy | **Exception added (constitution 2.1.0, owner-approved 2026-12-05).** Live streams the owner's audio to Google without the on-device owner voice check, which cannot gate a continuous stream without breaking turn-taking. Justification: the owner chose this trial explicitly; it runs only in voice mode the owner opens, the mic closes with it, and the old pipeline (with the check) stays the fallback. The key stays on the server. Free-tier data may be used by Google (stated in spec). |
| IV. One codebase | Live protocol lives once in `core/src/live.rs` for phone and desktop; the web mirrors it in Dart with a note pointing at the Rust module. |
| V. Plain Indonesian | New messages (voice unavailable, session ended, limit reached) go through l10n in everyday words. |

## Project Structure

```text
sorarin/server/
├── src/config/sorarin.rs           # GEMINI_API_KEY in PROVIDER_KEY_VARS
├── src/services/agent.rs           # system_prompt_voice(), gemini_tools() (functionDeclarations from tools())
├── src/http/handlers/voice.rs      # POST /voice/live (token), POST /voice/tool
├── src/routes/mod.rs               # routes, throttled
└── tests/voice_tests.rs

sora/core/src/live.rs               # Live session: connect(token), send_audio, recv -> LiveEvent; pure parse/build fns
sora/app/native/hub/src/actors/phone/{mod.rs,live.rs}   # phone voice mode through Live
sora/host/src/{hub.rs,live_voice.rs}                     # desktop voice mode through Live
sora/app/native/hub/src/signals/mod.rs                   # Voice{on, live: Option<LiveTicket>}
sora/app/lib/features/assistant/data/live_token.dart     # POST /voice/live via ApiClient (all platforms)
sora/app/lib/features/assistant/engine/{web_engine.dart,live_web.dart}
sora/app/web/live-worklet.js        # mic capture → PCM16 16 kHz frames
sora/app/web/_headers               # Permissions-Policy: microphone=(self)
sora/app/lib/features/chat/view/chat_view.dart          # drop the isWeb early return
```

## Design decisions

- **Token flow**: Dart fetches `POST /voice/live` (it holds the session and `ApiClient` on every platform) and hands
  `{token, model}` to the engine: web uses it directly, phone/desktop get it with the voice-on command.
- **Tool flow**: phone/desktop call `POST /voice/tool` from Rust with the session token already injected as the
  provider key (`net::post_json`); web calls it through `ApiClient`.
- **Fallback**: `/voice/live` answers 503 `voice_unavailable` when the key is missing or Google refuses. Phone/desktop
  then start the existing voice pipeline (`live: None`); web shows the l10n message.
- **Chat transcript**: `inputTranscription` → `user` event when the model starts its turn; `outputTranscription`
  accumulates into `part`; `turnComplete` → `done`. `interrupted` flushes the speaker queue (`Queue` clear on phone,
  `Aplay` stop on desktop, AudioBufferSource stop on web).
- **Echo**: phone keeps its AEC before frames leave; desktop/web rely on OS/browser echo cancellation
  (`echoCancellation: true` on web).
- **Wake word**: unchanged on device; it opens voice mode, which then uses Live.
- **Web mic**: `app/web/_headers` currently forbids the microphone (`microphone=()`); it becomes `microphone=(self)`.

## Complexity Tracking

| Violation | Why Needed | Simpler Alternative Rejected Because |
|-----------|------------|-------------------------------------|
| Principle III (owner check before audio leaves) | Live is a continuous stream; per-utterance gating breaks barge-in and server VAD | Gating turns Live back into the STT pipeline the trial compares against |
| `tungstenite` TLS feature in core | Rust needs a wss client on Android and Windows | Routing audio through Dart on phone/desktop would duplicate the hub's mic/speaker/AEC |
