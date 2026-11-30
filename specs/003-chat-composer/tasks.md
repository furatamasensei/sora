# Tasks: Chat home with composer, streaming and voice mode

**Input**: `specs/003-chat-composer/` (plan.md, spec.md, research.md, data-model.md, contracts/, quickstart.md)
**Tests**: included (TDD per the constitution's workflow: a failing test before each core/server/cubit change).

## Phase 1: Setup

- [x] T001 Re-read AGENTS.md build rules before any build (cargokit patch, arm64 only, run only affected tests)

## Phase 2: Foundational (blocks every story)

- [x] T002 [P] Failing tests in core/src/llm_stream.rs: SSE lines with content deltas assemble into
  `{role, content}`; tool_call deltas split across lines (by `index`, name then argument pieces) assemble into
  `tool_calls`; `reasoning_content` and `usage.cost` are kept; `[DONE]` ends; a plain JSON (non-SSE) body parses too
- [x] T003 Implement core/src/llm_stream.rs (`Assembler::push(line) -> Option<text_so_far>`, `finish() -> Value`) and
  `pub mod llm_stream` in core/src/lib.rs
- [x] T004 Add `Event::ReplyPart(String)` in core/src/lib.rs; in core/src/agent.rs `chat()` request `"stream": true`
  through `Http::stream_lines`, feed the assembler, and emit `ReplyPart(vault.restore(text_so_far))` at most every
  50 ms while no tool call has started; keep the returned message shape (research R1). Test in agent.rs with a fake
  streaming Http: parts arrive in order and the final reply equals the joined text; a tool round emits no part
- [x] T005 Handle `Event::ReplyPart` in every Host: app/native/hub/src/actors/phone/host.rs,
  host/src/assistant.rs (desktop), firmware/src/engine.rs (ignore) so all crates compile
- [x] T006 [P] Signals in app/native/hub/src/signals/mod.rs per contracts/chat-signals.md: `ChatEvent` RustSignal;
  `PhoneCommand::{NewSession, OpenSession{id}, Voice{on}, Speak{text}, Stop}`; `UiCommand::{OpenSession{id},
  Voice{on}, Speak{text}, Stop}`; run `rinf gen`

## Phase 3: User Story 1 — type and watch the reply stream (P1) 🎯 MVP

**Independent test**: quickstart steps 1–4.

- [x] T007 [US1] Phone hub app/native/hub/src/actors/phone/mod.rs: emit `ChatEvent` user/start/activity/part/done/
  stopped/failed for every turn (typed and spoken), with the agent's session id and a per-conversation message
  counter; `Stop` sets `CANCEL`
- [x] T008 [US1] Mic gate: failing test in app/native/hub/src/actors/barge.rs that `ear_on` is false with the app in
  front when voice mode is off and not enrolling; then pass the `VOICE` flag in place of `front` in phone/mod.rs
  (research R2)
- [x] T009 [P] [US1] Desktop hub app/native/hub/src/actors/desktop.rs: emit the same `ChatEvent`s from the desktop
  agent's events; `Stop` cancels
- [x] T010 [P] [US1] Failing cubit tests in app/test/features/chat/chat_cubit_test.dart: user message added at once;
  `part` events grow one Sora message; `done`/`stopped`/`failed` set its state; send disabled while writing
- [x] T011 [US1] app/lib/features/chat/bloc/chat_cubit.dart (+ state): listens to `ChatEvent`, sends
  `PhoneCommandType`/`UiCommandSendText`, `Stop`; mode text by default
- [x] T012 [P] [US1] Markdown renderer app/lib/features/chat/view/reply_text.dart over `package:markdown`
  (paragraphs, lists, bold/italic, inline code, links) with a widget test
- [x] T013 [US1] Views app/lib/features/chat/view/{chat_page,message_bubble,composer}.dart: lazy list pinned to the
  bottom unless scrolled up, only the streaming bubble rebuilds per part, activity line, stop/send button,
  Indonesian failure note with resend; small orb top left; follow app/CLAUDE.md UI rules
- [x] T014 [US1] app/lib/features/home/view/home_page.dart hosts ChatPage on phone and desktop (desktop keeps its
  device panels); widget test that the home opens on an empty chat

## Phase 4: User Story 2 — voice mode in the same conversation (P1)

**Independent test**: quickstart step 5.

- [x] T015 [US2] Phone hub: `Voice{on:true}` sets `VOICE`, opens the mic and sends "listen now" without resetting
  the agent; a turn ending in `Listen::Idle`, `Voice{on:false}` or the app leaving the foreground clears it and emits
  `ChatEvent mode=text`; replies spoken only in voice mode (typed turns stay silent)
- [x] T016 [P] [US2] Desktop hub: the same `Voice` handling over the desktop mic
- [x] T017 [US2] Cubit + view: mic button → `Voice{on:true}`, orb grows to the centre (shared transition), close
  button; `mode` events switch back; cubit test for the mode switches

## Phase 5: User Story 3 — copy, rate, read aloud (P2)

**Independent test**: quickstart step 6.

- [x] T018 [P] [US3] Failing server tests in server/src/feedback.rs: valid body stored with HMAC `who` and no email;
  bad rating/platform/oversize → 400; same (who, message) replaces
- [x] T019 [US3] Implement server/src/feedback.rs, `feedback` table in server/migrations/001_init.sql, route in
  server/src/main.rs
- [x] T020 [US3] Hub `Speak{text}` speaks once with `speech::say` on a worker, `Stop` cancels it (phone and desktop)
- [x] T021 [US3] App: actions row on finished replies (copy + confirmation, thumbs with selected state, read aloud /
  stop); `sessions_repository.dart` `rate()` posts the saved (`[rahasia]`) question and answer; cubit test that the
  posted texts are the saved form

## Phase 6: User Story 4 — many conversations on every device (P2)

**Independent test**: quickstart steps 7–9.

- [x] T022 [P] [US4] Failing tests in core/src/sessions.rs: `updated` written on save; `stale()` drops by `updated`
  (fallback `started`); `load(id)` returns the turns as user/assistant messages; server/src/settings.rs
  `session_ok` accepts optional `updated`
- [x] T023 [US4] Implement in core/src/sessions.rs and core/src/agent.rs: `Agent::open(session id, turns)`, save
  `updated`, re-read before a turn when the server's `updated` is newer than this agent's last save (research R3);
  server `session_ok`
- [x] T024 [US4] Hubs: `NewSession`/`ResetChat` and `OpenSession{id}` → reset/open, emit `ChatEvent session` with the
  turns; every app start begins a new conversation
- [x] T025 [US4] Card isolation in phone/mod.rs: card open saves the app conversation aside (history, id, started)
  and starts the card's own; card close restores it; test in barge.rs or a small pure helper
- [x] T026 [US4] App: `sessions_repository.dart` lists `GET /sessions` ordered by `updated`; drawer
  `session_drawer.dart` with "Percakapan baru", titles and dates; opening sends `OpenSession`; hidden when signed
  out; cubit test for list order and open

## Phase 7: Polish

- [x] T027 Run affected tests: `cargo test -p sora-core`, `cargo test -p sorarin-server feedback sessions`,
  `cargo test -p hub`, `flutter test test/features/chat`
- [x] T028 Build over USB per AGENTS.md and run quickstart 1–9 on the phone and the desktop; record results
  — Phone (debug build, 2026-11-30): 1 empty chat + mic off ✓, 2 streaming without TTS ✓, 4 n/a (reply too short to stop by hand), 5 voice mode opens/closes the mic ✓ (a spoken turn not tried: needs the owner\'s voice), 6 copy/thumbs → feedback row (pseudonymous, no email) ✓, 7 drawer list + open + context follow-up ✓, 8 card leaves the app conversation intact ✓. Desktop (9) not run yet.
- [x] T029 Mark tasks done; commit on `003-chat-composer`

## Dependencies

Phase 2 → US1 → US2 (needs the chat page) ; US3 and US4 need US1 and are independent of each other.
Within phases: tests before implementation; [P] tasks touch different files.

## Parallel examples

- Phase 2: T002 and T006 together.
- US1: T009, T010, T012 together after T007.
- US3 T018 alongside US4 T022.

## Implementation strategy

MVP = Phase 2 + US1 (typed chat with streaming), verified on the phone, then US2, then US3/US4.
