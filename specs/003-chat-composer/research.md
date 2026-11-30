# Research: Chat home with composer, streaming and voice mode

## R1. Streaming the reply

- **Decision**: In `Agent::chat`, request `"stream": true` and read the SSE lines with the existing
  `Http::stream_lines` (already used by TTS). A new `llm_stream` module assembles the deltas (`content` pieces and
  `tool_calls[i].function.{name,arguments}` pieces by index, plus `reasoning_content` and `usage`) into the same
  message shape `chat` returns today, so the tool loop is unchanged. While content arrives and no tool call has
  started, the agent emits `Event::ReplyPart(text_so_far)` — the whole text so far, vault-restored — at most every
  50 ms.
- **Rationale**: whole-text-so-far (not deltas) survives vault placeholders split across chunks and dropped
  events; one code path for every provider that speaks OpenAI-style SSE (OpenRouter, the server proxy).
- **Alternatives**: separate streaming only for the last round (needs knowing it is last: impossible before the
  answer); token deltas to the UI (placeholder splitting, ordering).
- **Fallback**: a provider that answers without SSE (plain JSON body) is parsed as today.

## R2. Text mode, voice mode and the mic

- **Decision**: a hub-level `VOICE` flag. Text mode: the phone mic stays closed even with the app in front
  (`ear_on` gets the voice flag in place of `front`); typed text uses `PhoneCommand::Type` (answers silently,
  exists). Voice mode: `PhoneCommand::Voice{on:true}` sets the flag and sends the same "listen now" as the card
  (`Cmd::AssistOpen` without resetting the agent). The conversation ending (`Listen::Idle` after a turn) clears the
  flag and tells the UI (`ChatEvent` mode change).
- **Rationale**: reuses the card's proven path; keeps the user's choice that text mode never listens.

## R3. Conversations

- **Decision**: one agent, its history = the current conversation. `NewSession` resets it; `OpenSession{id}` loads
  that session's turns (`sessions::load`) as user/assistant messages and adopts its id and started time. The card
  saves the app conversation aside (history + id) on open and restores it on close. Sessions gain `updated`
  (last activity); `stale()` orders by it. Before a turn on a session last saved by this device, the agent compares
  the server's `updated` with its own and reloads when newer (another device continued it).
- **Rationale**: the existing `/sessions` already holds exactly the user's words and final replies.
- **Alternatives**: a separate "conversations" store (duplicate); server-side append (more server code; one device
  at a time is the normal case).

## R4. Feedback

- **Decision**: `POST /feedback {rating: "up"|"down", question, answer, model, platform}` on the server, authenticated
  like other routes, stored unsealed with `time` and `who = HMAC-SHA256(server secret, account sub)` hex. One row per
  (who, message id) — re-rating replaces. The app sends the `[rahasia]` form of both texts (the saved turns), never
  the restored on-screen text.
- **Rationale**: the user chose team-readable feedback; the pseudonymous key groups without identifying.

## R5. Read aloud

- **Decision**: `PhoneCommand::Speak{text}` / desktop equivalent: the hub speaks the text with the configured TTS
  (`speech::say`) on its audio thread; `Stop` cancels it. Uses the reply's spoken form (vault `spoken`), i.e. the
  saved `[rahasia]` text is spoken as-is.

## R6. Rendering

- **Decision**: replies rendered from markdown with a small renderer over `package:markdown` (paragraphs, lists,
  bold/italic, inline code, links) into `Text.rich`; the streaming bubble re-parses only itself.
- **Alternatives**: a full markdown widget package (new dependency; not needed for chat replies).
