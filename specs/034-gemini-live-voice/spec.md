# Feature Specification: Gemini Live voice mode on every platform

**Feature Branch**: `034-web-voice-live`

**Created**: 2026-12-05

**Status**: Draft

**Input**: User description: "Voice mode through Gemini Live on web, phone and desktop, with Sora's chat tools. Source design: docs/superpowers/specs/2026-12-05-web-voice-gemini-live-design.md"

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Talk to Sora by voice in the browser (Priority: P1)

The owner opens Sora in a browser tab, taps the mic in the composer and speaks. Sora answers aloud, in her own
persona, and the exchange appears in the chat as text. Today the browser has no voice mode at all.

**Why this priority**: It is the reported gap: the web version cannot enter voice mode.

**Independent Test**: In a browser, tap the mic, say "halo Sora, apa kabar?", hear a spoken reply and see both lines
in the chat.

**Acceptance Scenarios**:

1. **Given** a signed-in browser tab, **When** the owner taps the mic and allows the microphone, **Then** voice mode
   opens (the big orb), Sora listens, and a spoken answer follows the owner's sentence.
2. **Given** voice mode is open, **When** the owner taps stop, presses Back or leaves the page, **Then** listening and
   speaking stop and the microphone is released.
3. **Given** the owner refuses the microphone, **When** they tap the mic, **Then** the chat stays in text mode with the
   existing "microphone blocked" message.

---

### User Story 2 - Sora uses her tools while talking (Priority: P1)

While in voice mode the owner asks "apa agendaku besok?" or "tambahin todo beli susu". Sora looks it up or adds it,
then says the result.

**Why this priority**: The owner asked for full mode; a voice Sora that cannot read the agenda is not Sora.

**Independent Test**: In voice mode ask for tomorrow's agenda and add a todo by voice; the spoken answer matches the
agenda and the todo shows up in the todo list.

**Acceptance Scenarios**:

1. **Given** voice mode, **When** the owner asks about the agenda, todos, notes or finances, **Then** Sora answers from
   the owner's real data.
2. **Given** voice mode, **When** the owner asks to add a todo or a note, **Then** it is saved to the owner's account
   and Sora confirms it aloud.

---

### User Story 3 - The same voice on phone and desktop (Priority: P2)

On the phone and on the computer, voice mode uses the same Gemini Live conversation as the browser: same voice, same
persona, same tools, same feel.

**Why this priority**: The owner wants every platform consistent in one go; phone and desktop already have a working
voice mode, so the browser comes first.

**Independent Test**: Start voice mode on the phone and on the desktop app; each holds a spoken conversation with tool
use exactly as in the browser.

**Acceptance Scenarios**:

1. **Given** the phone or desktop app, **When** the owner starts voice mode (mic button or wake word), **Then** the
   conversation runs through Gemini Live with the same voice and tools as the browser.
2. **Given** Gemini Live is unavailable on the server (no key, quota exhausted), **When** voice mode starts on phone or
   desktop, **Then** the existing voice pipeline is used instead; in the browser a clear message says voice is
   unavailable.

### Edge Cases

- The free-tier quota or rate limit is hit mid-conversation: the session ends with a spoken or shown notice, the chat
  keeps what was said.
- The network drops: voice mode ends cleanly, the mic is released, the chat stays usable in text mode.
- The owner speaks over Sora: Sora stops speaking and listens (barge-in).
- A tool fails (e.g. Google Calendar not linked): Sora says she could not get it, as text chat does today.
- A session reaches the provider's maximum length: it ends with a notice and the owner can start again.
- The browser does not support the needed audio features: the mic button shows the "voice unavailable" message.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The browser composer MUST offer voice mode, like the phone and desktop do.
- **FR-002**: Voice mode on web, phone and desktop MUST run as one live spoken conversation with Gemini Live, with
  Sora's persona (the same system prompt as text chat: about, style, facts, local time).
- **FR-003**: Voice mode MUST have the tools text chat on the server has: read agenda, todos, notes, finances; add a
  todo; add a note. Tool calls MUST run on the server for the signed-in owner, as text chat runs them.
- **FR-004**: What the owner says and what Sora answers MUST appear in the chat as text turns.
- **FR-005**: The provider key MUST stay on the server; clients receive only a short-lived, single-use session token
  bound to Sora's configuration.
- **FR-006**: Only a signed-in owner MAY get a session token or run a voice tool call.
- **FR-007**: Ending voice mode (stop, Back, leaving the page or app) MUST end the session and release the mic.
- **FR-008**: The owner MUST be able to interrupt Sora while she speaks.
- **FR-009**: When Gemini Live cannot be used, phone and desktop MUST fall back to the existing voice pipeline; the
  browser MUST show why voice is unavailable.
- **FR-010**: The orb and voice UI MUST show listening, speaking and working-on-a-tool states the same way on every
  platform.

### Key Entities

- **Live session token**: short-lived, single-use permission for one voice session, bound to model, voice, persona and
  tool list.
- **Voice tool call**: a tool name plus arguments the voice model asks for; its result text goes back into the
  conversation.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: From tapping the mic to Sora listening takes under 3 seconds on a normal connection.
- **SC-002**: Sora starts speaking within 2 seconds of the owner finishing a sentence (no tool call).
- **SC-003**: In 20 test sentences of everyday Indonesian, Sora misunderstands fewer than in the same 20 sentences
  through the current voice pipeline (the comparison the trial is for).
- **SC-004**: All six tools work by voice on web, phone and desktop.
- **SC-005**: No client build or network trace contains the provider key.

## Assumptions

- The free tier of Gemini Live is used; the key's project has no billing linked. Google may use free-tier data.
- The key is a server setting (`GEMINI_API_KEY`), shared by all accounts on this server during the trial.
- Tools that live only on the device (hub actions, MCP connectors) are not available in voice mode; they stay in text
  mode on phone and desktop.
- The wake word keeps running on the device and opens voice mode, which then runs through Gemini Live.
- The voice is a Gemini Live voice; the current TTS voice setting does not apply in voice mode.
