# Implementation Plan: Sora on the web

**Branch**: `feat/web` | **Spec**: `specs/022-web-app/spec.md`

## Summary

Build the same Flutter app for the browser with a separate entry point (`lib/main_web.dart`), keep every platform
difference behind conditional exports, and move Sora's brain to the server: one shared agent module used by both the
scheduled automations and a new authenticated `POST /chat` that answers in the app's chat events.

## Technical context

- Flutter (Dart ^3.14), Material 3 dark, existing cubits/repositories; no new packages.
- Server: Laravel for Rust (`laravel-rust` 0.1.4), axum re-exported for the streaming body.
- Hosting: Cloudflare Pages (`web/_headers`, `web/_redirects`, `tools/deploy_web.ps1`).
- Testing: `flutter test` for the SSE parser and the web transport; server integration tests with a mocked provider.

## Constitution gate

Reuse the app's own helpers (`ApiClient`, `showAdaptiveSheet`, `DrawerTile`, `context.l10n`); no new dependency; the
smallest diff that makes the browser build compile and chat. Localization: no new user-facing string was added (the
web reuses the existing texts; the server sends the app's existing codes).

## Platform seams (new files)

| File | Purpose |
| --- | --- |
| `core/platform.dart` + `_io`/`_web` | isWeb/isAndroid/isDesktop, platform name, home pref files, temp files |
| `core/prefs.dart` + `_io`/`_web` | a small setting read before the first frame (language, theme) |
| `app/services_platform.dart` + `_io`/`_web` | the parts only a device or a tab can make (cache, engine, store, updater) |
| `features/chat/data/chat_event.dart` | the chat event without the Rust bindings |
| `features/chat/data/chat_transport*.dart` | words out + events back: the hub's signals, or the server's turn |
| `features/chat/data/chat_sse.dart` | the frame parser (pure, unit-tested) |
| `features/assistant/engine/web_engine.dart` | the Engine in a tab: no voice, no devices |
| `features/assistant/engine/sora_view_native.dart` | the bindings' `PhoneView`/`UiView` → `SoraView` |
| `features/auth/data/google_auth_{platform,io,web}.dart` | the phone's picker, the computer's loopback, the browser's GIS |
| `core/network/pinning_platform*.dart` | the pinned adapter on a device, none in a browser |
| `features/notes/data/note_images*.dart` | a kept note image on disk, or in memory in a tab |

## Server (Sorarin worktree)

| File | Change |
| --- | --- |
| `server/src/services/agent.rs` | new: the turn, the prompts, the tools, the readers, the metering |
| `server/src/actions/automations.rs` | uses the module; its own behaviour unchanged |
| `server/src/http/handlers/chat.rs` | new: `POST /chat`, SSE |
| `server/src/routes/mod.rs` | route under the subscription middleware, 20/min, 256 KB, no timeout |

## Phases

1. Server: shared agent + chat endpoint + tests.
2. App: platform seams (compile boundary), then chat transport, then the web engine and services.
3. Host files, deploy script, docs.
4. Tests: SSE parser, web transport (refusals and frames), server turn.

## Risks

- The chat has no live token streaming (see research R3).
- A tab's cache is memory-only (`MemCacheStore`): a reload refetches.
- Cloudflare Pages needs the server's `WEB_ORIGINS` and Google's authorized origins to include the new domain.