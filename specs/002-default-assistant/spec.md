# Feature Specification: Sora as the phone's default assistant (overlay)

**Feature Branch**: `002-default-assistant`
**Created**: 2026-11-30
**Status**: Draft
**Input**: Approved design `docs/superpowers/specs/2026-11-30-default-assistant-design.md`

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Ask about what is on screen (Priority: P1)

The user is looking at a photo of a duck in any app, does the phone's assistant gesture, and asks "ini apa?". A Sora
card appears at the bottom over that app, Sora hears the question right away and answers about the duck (kind,
family, …), the app still visible above the card.

**Why this priority**: the reason to be the default assistant: help with whatever the user is looking at.

**Independent Test**: With Sora set as default assistant, open a picture in the gallery, do the gesture, ask "ini
apa?"; the card shows the question and an answer describing the picture.

**Acceptance Scenarios**:

1. **Given** Sora is the default assistant and an app shows a picture, **When** the user does the gesture and asks
   "ini apa?", **Then** the card opens over the app within a second and Sora answers about the picture.
2. **Given** the card is open, **When** the user asks a follow-up ("jenisnya apa?"), **Then** Sora answers without a
   wake word, using the same screen.
3. **Given** the card is open, **When** the user closes it (tap outside or the close button), **Then** the card goes away
   and the mic used for the session is released.

---

### User Story 2 - Become the default assistant (Priority: P1)

From Sora's settings (and onboarding) the user taps "Jadikan Sora asisten default", lands on the system page, picks
Sora, and returns to see that Sora is now the assistant.

**Why this priority**: nothing else works until the user has picked Sora.

**Independent Test**: tap the row, choose Sora on the system page, come back; the row shows Sora is the assistant.

---

### User Story 3 - Act on what is on screen (Priority: P2)

On a transfer receipt screen the user says "catat ini"; Sora records the expense. On a place's page "antar ke sini"
starts navigation; on an event "masukin kalender" adds it.

**Independent Test**: show an e-wallet receipt, gesture, say "catat ini"; the money record appears in Keuangan.

---

### User Story 4 - Read the page behind the screen (Priority: P3)

In a browser on a long article the user asks "ringkas artikel ini"; Sora reads the whole page from its link, not just
the visible part, and summarizes it.

**Independent Test**: open an article, gesture, ask for a summary; the summary covers content below the visible part.

### Edge Cases

- A screen the app protects (banking, password fields): no picture; Sora says it can't see that screen.
- The user turned off "use screenshot/text" for the assistant: Sora still answers and says it can't see the screen when
  asked about it.
- Sora is closed: the gesture opens the full Sora app (the card works from the next gesture); signed out: the card
  says so with a button to open Sora.
- Glasses connected: during the card the phone listens; after it closes the glasses are the brain again.
- No network: the card says Sora can't connect, in plain words.
- The gesture while the card is already open: the same session continues (no second card).

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Sora MUST be selectable as the phone's default digital assistant.
- **FR-002**: The assistant gesture MUST open a Sora card at the bottom of the screen over the current app, keeping the
  app visible.
- **FR-003**: The card MUST show Sora's state (listening, thinking, speaking), what Sora heard, and Sora's reply as it
  arrives.
- **FR-004**: Sora MUST start listening when the card opens, without a wake word, and keep listening for follow-ups
  while the card is open.
- **FR-005**: Sora MUST be able to see the screen the user was on (picture and text) to answer questions about it.
- **FR-006**: Sora MUST be able to read the page behind the screen when the app provides its link.
- **FR-007**: Screen content MUST be usable with Sora's existing abilities (money records, navigation, calendar,
  lists).
- **FR-008**: Settings and onboarding MUST offer "Jadikan Sora asisten default" and show whether Sora is the assistant.
- **FR-009**: When the screen is protected or screen access is off, Sora MUST say plainly that it can't see it.
- **FR-010**: The screen MUST be read only when the user opens the card; nothing is captured otherwise.
- **FR-011**: One brain: the card uses the running Sora, never a second copy answering.
- **FR-012**: While the card is open the phone listens even when the glasses are connected.

### Key Entities

- **Assist session**: from the gesture to closing the card; holds the screen picture, screen text and link.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: The card appears within 1 second of the gesture when Sora is running.
- **SC-002**: "Ini apa?" on 10 different pictures gets an answer naming the main subject in at least 9.
- **SC-003**: The user can make Sora the default assistant from the settings row in under 30 seconds.
- **SC-004**: "Catat ini" on an e-wallet receipt creates the right money record (amount and merchant) in 4 of 5 tries.
- **SC-005**: No screen data leaves the phone when the card was not opened (verified by logs over a day of use).

## Assumptions

- Android 10 or newer (the assistant role and gesture exist).
- The user accepts the system's screen-access toggles as on by default.
- Reading a page uses its public link; pages behind a login may not be readable.
- The overlay's look follows the app's theme; it is a compact card, not the full Sora screen.
