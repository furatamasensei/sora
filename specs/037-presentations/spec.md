# Feature Specification: Presentations

**Feature Branch**: `feat/presentation`

**Created**: 2026-12-06

**Status**: Draft

**Input**: Owner's request: Sora can make a presentation file on request, composed freely by the model (no
template, so every deck is its own work), shown right in the chat and kept in Library under a tab that switches
between slides and pictures. Design: `docs/superpowers/specs/2026-12-06-slides-design.md`.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Ask for a deck and get one (Priority: P1)

The owner asks for a presentation ("buatkan deck 8 slide soal rencana Q1"). Sora proposes a plan card with the
deck's title and its outline; once the owner confirms, Sora composes every slide itself - background, text, boxes,
lines, pictures - into a Google Slides file in the owner's Sora folder, and answers with the file's link.

**Why this priority**: without a deck nothing else in this feature exists.

**Independent Test**: with the Slides integration installed, ask for a 5-slide deck; a Google Slides file with
five composed slides appears in the Drive Sora folder, and the tool result names it.

**Acceptance Scenarios**:

1. **Given** the Slides integration installed, **When** the owner asks for a deck and confirms the plan, **Then** a
   presentation file exists in the Sora folder with the asked number of slides and the link opens it.
2. **Given** the plan is cancelled, **Then** no file is created.
3. **Given** the Slides integration is not installed, **Then** Sora says so plainly and offers nothing else.
4. **Given** a deck larger than 30 slides or a slide with more than 14 elements, **Then** the call is refused with
   the limit named, and nothing is created.

---

### User Story 2 - See the deck in the chat (Priority: P2)

The reply under the confirmed plan shows the deck as a card: its first slide, the title, how many slides, a tap
that opens the slides in the app, and a way to open the file in Google Slides.

**Why this priority**: the owner asked for the result in the chat page, not behind a browser.

**Independent Test**: make a deck; the reply shows a cover card; tapping it opens the slide viewer at slide 1.

**Acceptance Scenarios**:

1. **Given** a deck was just made, **When** the reply shows, **Then** one card shows its cover, title and slide count.
2. **Given** the card, **When** the owner taps it, **Then** the slides open one per page, pinch to zoom, swipe
   between them.
3. **Given** the card, **When** the owner chooses Open in Google Slides, **Then** the file opens in the browser.
4. **Given** a page image cannot be loaded, **Then** a plain line says so and the rest of the deck still swipes.

---

### User Story 3 - Find decks in Library (Priority: P3)

Library has two tabs: Presentasi and Gambar. Presentasi lists the owner's decks, newest first, as covers; a tap
opens the deck; Gambar is the page it is today. Scrolling to the end loads older decks.

**Why this priority**: it is how a deck is found again; the pictures page already exists and only gains the switch.

**Independent Test**: after three decks, Library shows three covers newest first, and Gambar still shows the
pictures.

**Acceptance Scenarios**:

1. **Given** the owner opens Library, **Then** Presentasi is selected and shows the decks newest first, two per row.
2. **Given** the owner taps Gambar, **Then** the pictures grid shows and scrolls as before.
3. **Given** no deck exists, **Then** the Presentasi tab says how to make one; the tab itself is still there.
4. **Given** an open deck, **When** the owner swipes, **Then** the slides move in order and the counter follows.
5. **Given** an open deck, **Then** Share sends the current slide and Open in Google Slides opens the file.

---

### Edge Cases

- A deck with one slide: cover, viewer and counter all work.
- A slide whose picture (`att:`) no longer exists: the deck is still made, that one image is left out, and the tool
  result says so.
- The same owner asks for a deck twice in a row: two files, two Library rows, both kept.
- A Google token that expired mid-deck: the deck is cleaned up (file, thumbnails, temporary images) and the answer
  is the "connect again" line, never a half deck.
- The 51st deck: the oldest leaves Library (its Google file stays); the newest still shows.
- Thumbnail fetch fails for one page: treated as a failed deck (cleaned up), not as a deck with a hole.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Sora MUST compose a deck from a title and a list of slides, each slide a background plus freely
  placed elements (text, box, line, picture) given in proportions of the page.
- **FR-002**: Creating a deck MUST be a confirmed change: the owner sees the deck's title and outline in the plan
  card, and nothing is created if they cancel.
- **FR-003**: A deck MUST be a Google Slides file in the owner's Sora folder, with a link Sora answers with.
- **FR-004**: Every slide MUST be stored as an account picture the app can load, in page order, right after the
  deck is made.
- **FR-005**: The chat MUST show a deck card (cover, title, slide count) with a viewer and a Google Slides link.
- **FR-006**: Library MUST have two tabs, Presentasi (default) and Gambar, each keeping its own scroll and state.
- **FR-007**: `GET /library` MUST list decks for the account, newest first, one page at a time, and keep listing
  drawn pictures as it does today.
- **FR-008**: Sora MUST be able to read back the text of a deck she made.
- **FR-009**: A failed deck MUST leave nothing behind: no file, no stored pictures, no Library row.
- **FR-010**: The labels, empty states and failure lines MUST exist in the four app languages.
- **FR-011**: The Slides integration MUST appear on the Integrasi page like the other Google tools, installable
  per account.

### Key Entities

- **Deck**: the owner's presentation - Google file id, title, link, its slide pictures in order, when it was made.
- **Slide picture**: one page of the deck, stored as the account's attachment (`source = "presentasi"`).

## Success Criteria *(mandatory)*

- **SC-001**: A 8-slide deck made from one request opens in Google Slides with every text and picture where Sora
  put it.
- **SC-002**: The reply, the deck card and Library all appear without leaving the app.
- **SC-003**: Asking "baca presentasinya" returns the deck's slide text, not an apology.
- **SC-004**: A cancelled plan creates nothing; a failed deck leaves no file in Drive and no Library row.

## Assumptions

- The account has the Slides integration installed and holds the `drive.file` scope.
- Page size is Google's 16:9 default; the API cannot change it.
- The app shows slide pictures, not a slide editor; editing happens in Google Slides.