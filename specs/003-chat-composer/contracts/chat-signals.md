# Contract: chat signals (rinf, hub ↔ Dart)

Shared by the phone hub (`actors/phone`) and the desktop hub (`actors/desktop.rs`).

## Rust → Dart: `ChatEvent` (RustSignal)

| Field | Type | Meaning |
|-------|------|---------|
| kind | string | `user` · `start` · `part` · `activity` · `tool` · `done` · `stopped` · `failed` · `session` · `mode` |
| session | string | the conversation's id |
| id | u32 | message number within the conversation (user and Sora each get one) |
| text | string | `user`: the words (typed or heard); `part`: Sora's whole reply so far (vault-restored); `done`: final text; `activity`: tool line; `tool`: the tool's name only, for analytics (008, phone); `failed`: plain Indonesian note; `mode`: `text` \| `voice` |
| turns | string | `session`: JSON array of `{role, text}` (an opened conversation's messages); `done`: the reply's stored form (secrets as `[rahasia]`), the text feedback sends; empty otherwise |

Order per exchange: `user` → `start` → (`activity` \| `tool` \| `part`)* → `done` \| `stopped` \| `failed`.
`part` is sent at most every 50 ms; each carries the whole text so far (a dropped one loses nothing).

## Dart → Rust

Phone (`PhoneCommand`), desktop (`UiCommand`):

| Command | Phone | Desktop | Effect |
|---------|-------|---------|--------|
| send typed text | `Type { text }` (exists) | `SendText { text }` (exists) | a silent turn in the current conversation |
| new conversation | `NewSession` | `ResetChat` (exists) | agent history cleared, new id; emits `session` with empty turns |
| open conversation | `OpenSession { id }` | `OpenSession { id }` | loads its turns as history; emits `session` with them |
| voice mode | `Voice { on }` | `Voice { on }` | on: mic open, listen now, spoken replies; off: mic closed |
| read aloud | `Speak { text }` | `Speak { text }` | speaks the text once; replaces one being spoken |
| stop | `Stop` | `Stop` | cancels the turn in progress or the speech |

Rules: `Voice{on:true}` never resets the agent. `Type` while a turn runs is refused by the UI (send disabled).
