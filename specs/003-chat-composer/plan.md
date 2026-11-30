# Implementation Plan: Chat home with composer, streaming and voice mode

**Branch**: `003-chat-composer` | **Date**: 2026-11-30 | **Spec**: [spec.md](spec.md)
**Input**: Feature specification from `specs/003-chat-composer/spec.md`; design
`docs/superpowers/specs/2026-11-30-chat-composer-design.md`

## Summary

The phone and desktop apps open on a text chat. The Rust agent stays the only brain: it streams the LLM's final
answer and reports the growing reply to the UI; typed text goes in through the existing commands; voice mode
reuses the assistant card's "listen now" path; conversations are the existing `/sessions` on the account,
extended with a last-activity time, reopened by loading their turns as the agent's history. A new unsealed
`/feedback` store takes thumbs ratings. Flutter gets one chat page shared by phone and desktop.

## Technical Context

**Language/Version**: Rust 2021 (sora-core, rinf hub, axum server), Dart/Flutter 3.50 (app)
**Primary Dependencies**: rinf 8.11 signals, serde_json, ureq (`Http::stream_lines` already streams SSE for TTS),
flutter_bloc, dio, `markdown` (already a dependency)
**Storage**: Postgres on the server: `sessions` (sealed per account, exists), new `feedback` table (unsealed)
**Testing**: `cargo test -p sora-core <name>`, `cargo test -p sorarin-server <name>`, `cargo test -p hub <name>`,
`flutter test <file>`; device checks over USB (quickstart)
**Target Platform**: Android (arm64 test phone), Windows/macOS/Linux desktop app
**Project Type**: mobile + desktop app with a Rust core and a Rust server
**Performance Goals**: user message on screen < 100 ms; streamed text visible as it arrives (UI updates batched
≤ 20 per second); no list rebuild per delta
**Constraints**: one brain (no LLM calls from Dart); sessions sealed; feedback only the rated exchange with secrets
as `[rahasia]`; mic closed in text mode; 8 GB laptop build rules (AGENTS.md)
**Scale/Scope**: 1 user per account, ≤ 50 stored conversations, conversations up to a few hundred messages

## Constitution Check

| Principle | Gate | Status |
|-----------|------|--------|
| I. Evidence before conclusions | Device verification of streaming, mic-off in text mode, cross-device reopen (quickstart) | PASS (planned) |
| II. Smallest complete change | Reuse `/sessions`, `Type` command, the card's listen-now path, `stream_lines`, `markdown`; one shared chat page | PASS |
| III. Owner's privacy | Sessions stay sealed; feedback only on tap, `[rahasia]` form, pseudonymous key, no email | PASS |
| IV. One codebase, three devices | Streaming lives in sora-core, so glasses and desktop get it too; one Flutter page for phone and desktop | PASS |
| V. Plain Indonesian | All new strings Indonesian; failures as plain notes | PASS |

Re-checked after design: no violations.

## Project Structure

### Documentation (this feature)

```text
specs/003-chat-composer/
├── spec.md
├── plan.md            # this file
├── research.md
├── data-model.md
├── contracts/
│   ├── chat-signals.md
│   └── server-api.md
├── quickstart.md
└── tasks.md           # /speckit-tasks
```

### Source Code (repository root)

```text
core/src/
├── agent.rs        # streamed final answer (Event::ReplyPart), load a session as history, keep-alive across
│                   # voice-mode wakes
├── llm_stream.rs   # NEW: parse SSE chat-completion deltas (content + tool_calls) into one message
├── sessions.rs     # `updated` time, cap by last activity, load(id), re-read before continuing
└── lib.rs          # Event::ReplyPart

server/src/
├── settings.rs     # session_ok accepts `updated`
├── feedback.rs     # NEW: POST /feedback (unsealed), pseudonymous key
├── db.rs, main.rs  # table + route
└── migrations/001_init.sql  # feedback table

app/native/hub/src/
├── signals/mod.rs  # ChatEvent (Rust→Dart); PhoneCommand::{OpenSession, NewSession, Voice, Speak, Stop};
│                   # desktop UiCommand equivalents
├── actors/phone/mod.rs  # emit ChatEvent; text mode = mic closed; voice mode; card session aside
└── actors/desktop.rs    # emit ChatEvent; same commands

app/lib/features/chat/            # NEW, shared by phone and desktop
├── bloc/chat_cubit.dart           # messages, streaming reply, mode, current session
├── data/sessions_repository.dart  # GET /sessions list; POST /feedback
└── view/{chat_page,message_bubble,composer,session_drawer}.dart
app/lib/features/home/view/home_page.dart   # hosts ChatPage (orb small/large transition)
app/test/features/chat/...                  # cubit + widget tests
```

**Structure Decision**: a new `features/chat` module (feature-first like `finance`, `todo`), Rust changes in the
existing crates, one new core module for SSE parsing and one server module for feedback.

## Complexity Tracking

None.
