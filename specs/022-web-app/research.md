# Research: Sora on the web

## R1 — Where the brain runs

A browser has no Rust hub and no microphone, so the turn must run on the server. The automation turn
(`actions/automations.rs`) already does exactly this over the account's own stores, metered, with the app's refusal
lines. Extracting it (chat call, prompts, tools, readers, loop) into `services/agent.rs` gives the web one
implementation to call instead of a second, divergent one. The automation keeps `Turn::scheduled` (six steps, 700
tokens, 2000-character summary) so nothing about it changes.

## R2 — SSE with the framework's own streamed body

`laravel::http::Streamed::channel(|sender| async { sender.send(bytes).await?; Ok(()) }).content_type(..)` is already
used by the proxy to pass an upstream stream through (`actions/proxy.rs`), so the chat endpoint builds its frames the
same way and no raw axum body is constructed by hand.

## R3 — One body of frames, not token-by-token

A frame-per-token stream would need the provider's `stream: true` deltas parsed into tool calls, and a browser reads
XHR responses whole (dio's web adapter buffers; `fetch` streaming would need `package:web` and a second code path).
The turn therefore runs to its answer and the SSE body carries `start`, one `activity` per tool, `part`, `done`.
`shortcut: the web chat shows no partial reply; upgrade when the page needs live typing.`

## R4 — Conditional exports, not a second app

Dart's `export 'x_io.dart' if (dart.library.js_interop) 'x_web.dart'` picks one file per platform, so
`main_web.dart` reaches only web variants of the engine, services, chat transport, Google sign-in, pinning and note
images. `services_io.dart` alone imports `dart:io`, `path_provider` and the native engines; the shared
`Services.withPlatform` factory keeps one wiring.

## R5 — Google sign-in in a page

`google_sign_in` 7.x has a web implementation backed by Google Identity Services: `initialize(clientId:)` then
`authenticate()`. The computer's loopback + PKCE flow cannot exist in a page, so it stays in `google_auth_io.dart`.

## R6 — Chat state

The server stores conversations per account (`/sessions`), but a web turn is stateless: the tab sends its last 20
turns, the server adds the system prompt (with what Sora remembers and the owner's style) and the tools. Stored
conversations and their archive stay the phone's for now.