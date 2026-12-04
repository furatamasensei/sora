# Feature Specification: Custom Instructions

**Feature Branch**: `feat/memory-instructions`
**Created**: 2026-12-03
**Status**: Implemented
**Input**: The owner adjusts Sora's behaviour with two fields, "Tentang kamu" (About you) and "Cara Sora menjawab" (How Sora should respond), each max 1500 characters with a counter, on their own page in Settings. Synced per account across devices (stored in the account's `/settings` document, read through `/prefs` so the glasses get them too), applied to every conversation — text and voice, phone, desktop and glasses. Empty = no effect. Changes apply to the next message without restart.

## Clarifications

### Session 2026-12-03

- Q: Where are the two fields stored? A: The account's `/settings` document as top-level `about` and `style` strings; read by every device through `GET /prefs` (the glasses carry a device token and cannot call `/settings`).
- Q: Who enforces 1500 characters? A: The app (`maxLength`) and the counter; the server's `/settings` merge already accepts arbitrary values, and the prompt truncation risk is the reason for the limit.
- Q: Do the instructions apply when they are empty? A: No; an empty field is left out of the prompt entirely.
- Q: Do the instructions apply with own API keys (no account)? A: No; they are account data. They are injected only through the signed-in `/prefs` read.
- Q: When exactly do edits apply? A: The next message: `core` re-reads `/prefs` at the start of each turn. No app restart, no new talk.
- Q: What if the server cannot be read? A: The previous known instructions are kept for that turn; with none known, Sora answers without them.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Tell Sora who you are (Priority: P1)

In Settings → Instruksi the owner writes "Aku Rina, tinggal di Sukamaju, kerja sebagai desainer" in "Tentang kamu". From the next message, Sora knows it in every new chat, by voice or text. The text is synced to the account and appears on the owner's other devices.

**Why this priority**: It is the feature itself: the owner's own context without repeating it every time.

**Independent Test**: Write a name in "Tentang kamu" on the phone, send a message; Sora uses the name. Open the desktop app: the same text is there.

**Acceptance Scenarios**:

1. **Given** the owner writes something in "Tentang kamu", **When** they send a message, **Then** the text is part of the system prompt.
2. **Given** the field was edited on another device, **When** the next message goes out, **Then** the new text is used.
3. **Given** the field is cleared, **When** a message goes out, **Then** no line about it is in the prompt.

---

### User Story 2 - Tell Sora how to answer (Priority: P1)

The owner writes "jawab singkat, pakai bahasa santai, jangan pakai emoji" in "Cara Sora menjawab". Every chat follows it, including the glasses and voice replies, and the two instructions do not overwrite each other.

**Why this priority**: Tone and length are what the owner notices most.

**Independent Test**: Write "jawab satu kalimat saja", ask a question with a long answer; the reply is short.

**Acceptance Scenarios**:

1. **Given** a style is set, **When** Sora answers on any device, **Then** it follows the style.
2. **Given** both fields are set, **When** the prompt is built, **Then** both appear in it.
3. **Given** a field contains 1500 characters, **When** the owner types more, **Then** the field stops at 1500 and the counter shows it.

### Edge Cases

- A save fails (offline): the text stays on screen, the page says plainly it could not save, and the next successful save sends it.
- The page closes while the debounce waits: the pending save is sent on close.
- An empty field, or only whitespace, is left out of the prompt.
- A device with own API keys has no account instructions; the prompt is unchanged.
- The instructions never carry a secret on their own; the same "no credentials" rule as memory applies to what the owner writes.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Settings MUST offer a page with two fields, "Tentang kamu" and "Cara Sora menjawab", each at most 1500 characters with a visible counter.
- **FR-002**: Both fields MUST be saved per account (`/settings` keys `about` and `style`) and read on every device, including the glasses, through `GET /prefs`.
- **FR-003**: Both MUST be applied to every conversation — text and voice, phone, desktop and glasses — from the next message after an edit, without a restart.
- **FR-004**: An empty or whitespace-only field MUST have no effect (no line in the prompt).
- **FR-005**: A failed save MUST keep the written text and say plainly that it could not be saved.
- **FR-006**: Changes MUST be saved a moment after the last keystroke, and on leaving the page.
- **FR-007**: All user-facing text MUST exist in the four app languages (en, id, ja, pt).

### Key Entities

- **Instructions**: `about` and `style`, strings 0..1500 characters, top-level keys of the account's sealed `/settings` document; surfaced as `/prefs`.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Text written in either field changes the next reply on every device.
- **SC-002**: Clearing a field removes its line from the prompt.
- **SC-003**: A 1500-character value round-trips unchanged through the app and the account.
- **SC-004**: No restart is needed for an edit to apply.