# Chat home with composer, streaming and voice mode (sub-project 1 of 3)

## Intent

Sora's app home becomes a text-first conversation like ChatGPT, on the phone and the desktop app. People
type by default; voice is one tap away. Replies stream in as they are written, every reply can be copied,
rated and read aloud, and past conversations can be reopened from any device. It brings Sora in line
with what people expect from an AI assistant and makes her usable where speaking is not.

This is sub-project 1. Next, separately designed: (2) slash commands in the composer, (3) generative UI
in the OpenUI Lang style ported to Flutter.

## Goals

- Phone and desktop app open on a chat: the current conversation, a composer at the bottom, the orb
  small at the top left.
- Typed messages and replies appear as a conversation; replies stream in word by word.
- Voice mode from a mic button: the orb grows, Sora listens at once (no wake word), replies are spoken.
  Voice turns join the same conversation as typed ones.
- Each reply: copy, thumbs up/down, read aloud.
- Many conversations: a list in the drawer, "new chat", reopen an old one and keep talking in it.
  Stored on the account (server), so phone and desktop see the same list.

## Non-goals

- The assistant card (power key / gesture) keeps its own look (shows the latest exchange only).
- Slash commands, generative UI: later sub-projects.
- Editing or deleting single messages; search across conversations; renaming conversations.
- The glasses: unchanged (they keep voice-only and still save their sessions).

## Anti-goals

- Two brains: the chat must be the same running Sora (Rust agent) that voice uses, never a second LLM
  path in Dart.
- The mic open in text mode: the user chose that the phone does not listen for "hai Sora" while in text
  mode (privacy, battery).
- Feedback leaking more than the rated exchange.

## Decisions taken with the user

| Question | Decision |
|----------|----------|
| Where | Phone app and desktop app (not the assistant card) |
| Order | Chat first, then slash commands, then generative UI |
| Default mode on open | Text mode |
| History model | Many conversations (drawer list, new chat, reopen) |
| Where stored | Server, on the account (sealed like other data), shared by phone and desktop |
| Wake word in text mode | No: the mic is off in text mode; voice only via the mic button |
| Voice and typed turns | One conversation |
| Thumbs up/down | Sent to the server **unsealed** with that question and answer, readable by the team for quality review; only the rated exchange, only on the user's tap |
| Who owns the conversation | The Rust agent (approach A below) |
| Where a conversation starts and ends | It continues while the app is open (leaving voice mode, "makasih" or an idle timeout do not start a new one) until "Percakapan baru"; every app start opens an empty chat (old ones are in the drawer) |
| The assistant card | Each card is its own session (listed in the drawer); the app's conversation is untouched and reloaded as the agent's history when the user comes back to the app |

### Calls made by the designer (check these)

- Feedback sends the exchange in its saved form: secrets the vault replaced stay `[rahasia]` in both the
  question and the answer, never the restored text shown on screen.
- Two devices on one conversation: before each turn the agent re-reads the session from the server when it
  changed elsewhere, so another device's turns are not overwritten (one device at a time is the common case;
  no server-side append).
- The drawer lists every session (app, assistant card, glasses), each can be continued. Sessions get an
  `updated` time; the list is ordered by it and the 50-session cap drops the least recently active, so a
  reopened old conversation is not deleted while in use.
- In the phone hub, the voice-mode wake ("listen now") must not reset the agent; only "Percakapan baru", an
  app start, and a card opening (which saves the app conversation aside and starts the card's own) do.

## Approaches considered

- **A. Rust owns the conversation (picked).** The agent streams the LLM's answer and emits pieces to the UI
  over new rinf signals; typed text goes in through the existing `PhoneCommand::Type` (desktop:
  `UiCommand::SendText`); Rust keeps saving sessions as today; Dart renders, lists old sessions from the
  server, and asks Rust to continue one. One brain for voice and text on both platforms.
- **B. Dart owns the chat.** Dart keeps the conversation and talks to `/sessions` itself; Rust only emits
  events. Easier UI wiring, but session logic would exist twice (Rust already saves) and voice and text
  sessions could drift apart. Rejected.

## Behaviour

### Text mode (default)

- Layout: orb (small, top left, shows Sora's state: idle / thinking / speaking), drawer button, the
  conversation, the composer (multi-line field, send button, mic button).
- Send: the user's bubble appears at once; a reply bubble appears and fills as text streams. While Sora
  works on tools (web search, finance…) the bubble shows the activity line ("Mencari di web…") until text
  arrives.
- While a reply is in progress the send button becomes **stop** (cancels the turn, same `CANCEL` as a
  cut-in; the partial reply stays, marked as stopped). The field stays editable; sending is disabled until
  the turn ends or is stopped.
- Replies are never spoken in text mode.
- Mic closed in text mode on the phone (no wake word). On the desktop, text mode likewise does not listen.

### Voice mode

- The mic button enters voice mode: the orb animates large to the centre, Sora listens at once (like the
  assistant card: no wake word), replies are spoken and still stream into the conversation behind/below
  the orb.
- Leaving voice mode: a close button, or the conversation ending ("makasih", idle timeout, the
  `akhiri_percakapan` tool): back to text mode, mic closed.
- Cut-ins work as today (owner voice only).

### Per-reply actions

- Copy: the reply's text to the clipboard.
- Thumbs up/down: one choice per reply (can change); sends `{rating, question, answer, model, time,
  platform}` to the server's feedback store (unsealed). Toggling again replaces the earlier rating.
- Read aloud: speaks that reply once with Sora's TTS, also in text mode; tapping again stops.

### Conversations

- Drawer: "Percakapan baru" and the list of past sessions, newest first (title = first user message,
  trimmed; date).
- Opening one shows its turns and makes it the current conversation: the next message continues it with
  those turns as the agent's history.
- New chat: empty conversation; the agent's history is reset.
- Signed out with own API keys (no server): the chat works for the current conversation only; no list.
- On the desktop, the existing chat list (`ChatPiece`) view is replaced by this chat page; the devices /
  WiFi / BLE panels stay where they are today.

## Architecture (approach A)

- **Core (`sora-core`).** The agent's final answer is requested with streaming (the HTTP layer already has
  `stream_lines`, used by TTS). Text deltas go out through a callback alongside the existing `interim`
  line callback; tool-call rounds stay non-streamed. Sessions: today the agent saves the user's words and
  final replies to `/sessions` after each turn (`sessions.rs`, plan 2026-11-30-sessions); add loading a
  session's turns as the agent's history.
- **Signals (rinf).** Rust → Dart: a chat event per message (user turn, reply started, reply delta, reply
  done / stopped / failed, with a message id and the session id). Dart → Rust: open session, new session,
  speak this text, voice mode on/off, stop. Phone and desktop hubs both emit the same chat events.
- **Server.** `/sessions` exists (sealed per account, newest 50). New `POST /feedback`, unsealed table
  for team review: rating, question, answer, model, platform, time, and a pseudonymous account key (not
  the email) so ratings from one account can be grouped.
- **App (Flutter).** A chat page shared by phone and desktop (cubit + widgets): message list (lazy list),
  reply bubble with streaming text and actions, composer, small/large orb with a shared transition,
  drawer list of sessions fetched from `GET /sessions`. Replies are rendered as markdown (they contain
  lists/bold); the app already depends on `markdown`.
- **Mic gate.** Text mode closes the phone mic (like leaving the app does today); voice mode opens it and
  puts Sora straight into listening, reusing the assistant card's path (`Assist`-style awake without a
  wake word).

## Constraints

- One brain (constitution): no LLM calls from Dart.
- Owner privacy: sessions stay sealed per account; only explicit feedback leaves unsealed, and only the
  rated exchange.
- Indonesian user-facing text, plain words, no technical errors to users.
- UI consistency rules in `app/CLAUDE.md` (theme, shared widgets, lazy lists).
- Performance: streaming must not rebuild the whole list per delta (only the growing bubble).

## Left to the builder

- Exact signal names and shapes; how deltas are batched (per token vs every ~50 ms).
- Markdown rendering widget (existing deps first; a small renderer over `package:markdown` is fine).
- Feedback table schema details and the pseudonymous key (e.g. HMAC of the account id with a server
  secret).
- The orb transition details, bubble styling within the app theme.
- How the desktop page is split between chat and the device panels.
