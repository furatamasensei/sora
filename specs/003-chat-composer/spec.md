# Feature Specification: Chat home with composer, streaming and voice mode

**Feature Branch**: `003-chat-composer`
**Created**: 2026-11-30
**Status**: Draft
**Input**: Approved design `docs/superpowers/specs/2026-11-30-chat-composer-design.md` (sub-project 1 of 3; slash
commands and generative UI follow separately).

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Type to Sora and watch the reply arrive (Priority: P1)

The user opens the Sora app (phone or desktop). It opens on an empty chat with a composer at the bottom and the
orb small at the top left. They type "berapa kurs dolar hari ini?" and send. Their message appears at once;
Sora's reply appears below and fills in word by word as it is written. While Sora works (searching the web)
the reply shows what she is doing. Nothing is spoken.

**Why this priority**: The core of the feature: a usable text conversation in the app, wherever speaking is not
possible.

**Independent Test**: Open the app, send a question, see the user message instantly and the reply growing
progressively until complete; no audio plays.

**Acceptance Scenarios**:

1. **Given** the app was just opened, **When** it shows the home, **Then** it is an empty chat with a composer and
   the small orb, and the microphone is not listening.
2. **Given** the empty chat, **When** the user sends a message, **Then** the message appears immediately and a
   reply starts appearing progressively, ending with the full answer.
3. **Given** a reply is being written, **When** the user taps stop, **Then** the reply stops where it was, is
   marked as stopped, and the user can send a new message.
4. **Given** Sora uses a tool (web search, finance), **When** no reply text has arrived yet, **Then** the reply
   shows a short line of what she is doing.
5. **Given** a reply fails (no connection), **When** it fails, **Then** the reply shows a plain Indonesian
   message and the user can resend.

---

### User Story 2 - Switch to voice in the same conversation (Priority: P1)

In the middle of a typed conversation the user taps the mic. The orb grows to the centre and Sora listens at
once, without a wake word. The user speaks; the spoken words and Sora's reply join the same conversation and
the reply is spoken aloud. Saying "makasih" or tapping close returns to text mode with the microphone off; the
conversation goes on.

**Why this priority**: Voice is Sora's strength; it must live inside the same conversation, not elsewhere.

**Independent Test**: Type one message, tap the mic, speak a follow-up that refers to the typed one ("yang tadi
dalam rupiah?"), hear a correct spoken answer, return to text mode and see all four messages in one
conversation.

**Acceptance Scenarios**:

1. **Given** text mode, **When** the user taps the mic, **Then** the orb grows, Sora listens immediately, and
   replies are spoken.
2. **Given** voice mode, **When** the user speaks, **Then** their words and the reply appear in the current
   conversation.
3. **Given** voice mode, **When** the user says "makasih", stays silent until the listening window ends, or taps
   close, **Then** the app returns to text mode, the microphone stops, and the same conversation continues.
4. **Given** text mode, **When** someone says "hai Sora", **Then** nothing happens (the microphone is off).

---

### User Story 3 - Act on a reply: copy, rate, read aloud (Priority: P2)

Under each finished reply are three actions. Copy puts the reply on the clipboard. Thumbs up or down records
the user's opinion and sends that exchange to the Sora team for quality review. Read aloud speaks the reply
once, also in text mode; tapping again stops it.

**Why this priority**: Expected chat affordances; the ratings drive Sora's quality.

**Independent Test**: On a reply, copy and paste it elsewhere; tap thumbs down and confirm the team's feedback
store received that question and answer; tap read aloud and hear it; tap again to stop.

**Acceptance Scenarios**:

1. **Given** a finished reply, **When** the user taps copy, **Then** the reply text is on the clipboard and a
   short confirmation shows.
2. **Given** a finished reply, **When** the user taps thumbs down, **Then** the choice is shown as selected and
   the team's feedback store has that rating with that question and answer; tapping thumbs up later replaces it.
3. **Given** the exchange contained a secret the user asked Sora to keep, **When** it is rated, **Then** the
   secret is not in what the team receives.
4. **Given** text mode, **When** the user taps read aloud, **Then** the reply is spoken once; tapping again
   stops it.

---

### User Story 4 - Many conversations, on every device (Priority: P2)

The drawer lists past conversations, most recently active first, with "Percakapan baru" at the top. The user
opens yesterday's conversation from the desktop on the phone, sees its messages, and keeps talking in it; Sora
remembers what was said there. Every app start opens a new empty chat. Talks held through the assistant card
appear in the list as their own conversations and never mix into the app's chat.

**Why this priority**: Makes the chat durable and shared across the user's devices.

**Independent Test**: On the desktop, have a conversation; on the phone open the drawer, open it, ask a
follow-up that depends on it, get a correct answer; restart the app and see an empty chat with the
conversation still in the drawer.

**Acceptance Scenarios**:

1. **Given** past conversations exist, **When** the user opens the drawer, **Then** they are listed most recently
   active first with a title (the first user message) and a date.
2. **Given** an old conversation, **When** the user opens it and sends a follow-up, **Then** the reply takes the
   earlier messages into account and the conversation moves to the top of the list.
3. **Given** a conversation is open, **When** the user taps "Percakapan baru", **Then** an empty chat starts and
   Sora no longer refers to the previous one.
4. **Given** the app chat is in progress, **When** the user uses the assistant card and comes back, **Then** the
   app chat is unchanged and continues, and the card's talk is a separate entry in the list.
5. **Given** the user is not signed in to the Sora account (own API keys), **When** they chat, **Then** the chat
   works but no list of past conversations is shown.

### Edge Cases

- The user sends while offline: the message stays, the reply shows a plain failure note with a resend action.
- A reply is stopped halfway: the partial text stays, marked as stopped, and is saved as said.
- The same conversation is continued on two devices in turn: neither device's messages are lost.
- An old conversation reopened and continued is not dropped by the limit on stored conversations while in use.
- A very long reply: the conversation keeps scrolling smoothly and stays pinned to the newest text unless the
  user scrolled up.
- The user leaves the app during voice mode: the microphone closes and the app is in text mode when they return.
- Feedback cannot be sent (offline): the selection stays and is sent later, or the user is told plainly.
- Read aloud is tapped while another reply is being read: the first stops, the second starts.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The phone and desktop apps MUST open on an empty text chat: a conversation area, a composer
  (multi-line text, send, microphone), a small orb at the top left showing Sora's state, and a drawer button.
- **FR-002**: In text mode the microphone MUST be closed and replies MUST NOT be spoken.
- **FR-003**: Sending MUST show the user's message immediately and a reply that grows progressively as it is
  written, with a short activity line while Sora uses tools before any text exists.
- **FR-004**: While a reply is in progress the user MUST be able to stop it; the partial reply stays, marked as
  stopped, and sending is possible again.
- **FR-005**: The microphone button MUST enter voice mode: the orb grows, Sora listens at once without a wake
  word, replies are spoken, and spoken turns join the current conversation.
- **FR-006**: Voice mode MUST end on close, on the user ending the talk ("makasih"), or at the end of the
  listening window, returning to text mode with the microphone off and the conversation unchanged.
- **FR-007**: Each finished reply MUST offer copy, thumbs up/down (one choice, changeable) and read aloud
  (speaks once in any mode; tapping again stops).
- **FR-008**: A thumbs choice MUST send the rating with that exchange's question and answer to a team-readable
  feedback store, with secrets kept by Sora replaced, without the user's email, but grouped per account by a
  pseudonymous key.
- **FR-009**: Conversations MUST be stored on the user's account (private to the account) and listed in the
  drawer most recently active first, with a title (first user message) and date, including talks from the
  assistant card and other devices.
- **FR-010**: Opening a past conversation MUST show its messages and continue it with them as Sora's memory;
  "Percakapan baru" MUST start an empty conversation with no memory of the previous one.
- **FR-011**: Every app start MUST open a new empty conversation.
- **FR-012**: An assistant card session MUST be its own conversation and MUST NOT change the app's current
  conversation, which continues when the user returns.
- **FR-013**: Continuing one conversation on two devices in turn MUST NOT lose either device's messages.
- **FR-014**: The stored-conversation limit MUST drop the least recently active conversations first.
- **FR-015**: Without a Sora account (own API keys), chat MUST work for the current conversation and the list of
  past conversations MUST be hidden.
- **FR-016**: All user-facing text MUST be plain Indonesian; failures MUST never show technical errors.

### Key Entities

- **Conversation**: an account's talk with Sora: id, title (first user message), started and last-activity
  times, device it began on, ordered messages. Private to the account.
- **Message**: one turn: who (user or Sora), text, state for Sora's (writing, done, stopped, failed).
- **Feedback**: a rating (up/down) on one reply with the exchange's question and answer (secrets replaced),
  model, platform, time and a pseudonymous account key. Readable by the team.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: The user's sent message appears within 100 ms, and the first words of the reply appear as soon as
  Sora starts writing (no waiting for the whole answer).
- **SC-002**: Scrolling a 100-message conversation while a reply streams stays smooth (no visible stutter).
- **SC-003**: Switching text → voice mode and Sora listening takes under 1 second.
- **SC-004**: A conversation started on one device opens on another device with all its messages, and a
  follow-up uses them correctly.
- **SC-005**: 100% of ratings reach the team's feedback store with their exchange; 0 contain a kept secret or the
  user's email.
- **SC-006**: In text mode the microphone is never open (verified on the device).

## Assumptions

- The existing account storage keeps up to 50 conversations per account; the limit now counts by last activity.
- Sessions saved by the existing voice flow already hold the user's words and Sora's final replies; tool details
  and photos are not part of a stored conversation.
- The assistant card keeps its current look; only its session handling changes.
- The glasses are unchanged; their talks may appear in the list.
- Desktop keeps its device panels (WiFi, Bluetooth, glasses); only the chat area changes.
- Slash commands and generative UI are out of scope here.
