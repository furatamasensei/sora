# Sessions: past talks and ending a talk

## Why
Every wake starts a fresh talk and the old one is gone (`Agent::reset`, in memory only), so "tadi lo ngomong apa?"
fails once a talk ends or drops. And Sora can't close a talk when asked, unless the user says one of a few
Indonesian words (`text::is_stop`); people speak every language, so that looks dumb.

## Goals
- A new wake still starts fresh, but Sora can open past sessions when asked, from any device (phone, desktop, glasses).
- Sora ends the talk when the user means it, in any language, and goes back to waiting for the wake word. The mic stays on.

## Non-goals
- No automatic carry-over of old context into a new talk.
- No sessions without a Sora account (own API keys): the tool is absent then, like `keuangan`.

## Approaches
- **A (picked): `/sessions` on the server, same pattern as `/finance`**: `{id: session}` merged server side, so two
  devices never overwrite each other. Least code.
- B: a table with one row per turn. Rejected: more server code for no user-visible gain.
- Local file per device: rejected, the user wants every device to remember.
- Ending by phrase list: rejected by the user. The model decides from intent via a tool.

## Design
- **Server** `GET/PUT /sessions` (`settings.rs`, like `finance_*`): body `{id: {started, device, turns: [{role:
  "user"|"assistant", text}]} | null}`, validated, 1 MB limit.
- **Agent**: after every turn, PUT its own session (upsert by session id), so a dropped talk is already saved. Only
  the user's words and Sora's final replies are kept: no tool results, attachment text or photos. Secrets stay as
  their `⟦rahasia-N⟧` placeholders. The client keeps the newest 50 and sends `null` for older ones. A failed save is
  logged and never blocks the reply.
- **Tool `sesi_lama`**: lists recent sessions (time, device, first line), or reads one (default: the last ended one).
- **Tool `akhiri_percakapan`**: the model calls it when the user means to end the talk, in any language. Sora says a
  short goodbye; the agent sets an `ended` flag; phone, desktop and glasses go back to waiting for the wake word
  (`Listen::Idle` / `Next::Idle`). The phrase list stays as a fast path.

## Builder's calls
Tool descriptions and prompt wording, the session id format, how a session is shown in `sesi_lama`.
