# Feature Specification: Paged lists (virtual scroll, pagination, infinite scroll)

**Feature Branch**: `023-paged-lists`

**Created**: 2026-12-04

**Status**: Implemented

**Input**: Every long list in the app (chat history, the drawer's conversations, finance records, notes, done to-dos,
the archive, search results, notifications, automation runs) must render lazily, load the next page as the user nears
the end, keep what it has when a page fails, never load a page twice, and open from the memory/disk cache with no
spinner. Endpoints whose data grows without bound get new cursor-paged variants (`?limit=&cursor=` →
`{items, next_cursor}`); the existing whole-map responses stay for the Rust core and older app versions.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - A long conversation list opens at once (Priority: P1)

The user opens the drawer with years of conversations. The list draws immediately from what this run already read
(or nothing), shows the newest conversations, and older ones arrive as the drawer is scrolled down. A conversation
saved while the user scrolls never appears twice and never hides one.

**Why this priority**: The drawer is on every screen and a whole-map read of every conversation and its turns is the
heaviest request in the app.

**Independent Test**: Server tests for `GET /sessions/page` (order, cursor stability under an insert, archived
filter), Flutter tests for the paged list (load more, no duplicates, retry).

**Acceptance Scenarios**:

1. **Given** 120 stored conversations, **When** the drawer opens, **Then** the newest page shows at once and the
   next page loads 600 dp before the end.
2. **Given** the user read the first page, **When** a new conversation is saved before they scroll on, **Then** the
   next page holds neither that conversation nor a repeated row.

---

### User Story 2 - Chat history reveals older messages while scrolling up (Priority: P1)

A long talk (a voice session of hundreds of turns) opens at its newest message. Scrolling up builds the older
messages a page at a time, and the bubble the user is reading stays exactly where it was.

**Why this priority**: A talk can hold hundreds of turns; building them all is the slowest chat frame.

**Independent Test**: Widget test: a chat with 200 turns draws 40 and reveals 40 more on scroll-up, with the scroll
offset anchored.

**Acceptance Scenarios**:

1. **Given** a stored talk of 200 turns, **When** it opens, **Then** the newest 40 are built and the list sits at
   the newest message.
2. **Given** the user scrolled to the top of what is built, **When** more turns exist, **Then** the next 40 appear
   above without the visible bubbles moving.

---

### User Story 3 - Any list in the app is lazy (Priority: P2)

Finance records, notes, done to-dos and the lists overview build only the rows on screen instead of every row.
A failed page is retried from the list itself.

**Why this priority**: Several screens still built a `Column` of every row (finance measured 330 ms to build and
450 ms to lay out at 100 records), so a big account froze the page.

**Independent Test**: Flutter widget tests for the shared list: a failed page shows an inline retry that loads the
page when tapped.

**Acceptance Scenarios**:

1. **Given** 500 records, **When** the page opens, **Then** only the visible rows are built.
2. **Given** the next page failed, **When** the user taps the retry, **Then** the page loads and the footer goes.

---

### Edge Cases

- Offline with a seeded list: the rows already read stay; the footer offers a retry instead of an empty page.
- Offline with nothing read: the page shows its empty text, not a spinner.
- Pull-to-refresh: the first page replaces the rows only once it arrives, so the list never flashes empty.
- A row archived or deleted from the drawer leaves both the drawer and the archive without a second network round.
- A cursor the server cannot read starts from the first page (never a 500).
- A talk with a single page has no cursor and never asks for more.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Every long list MUST render lazily (`ListView.builder`, `ReorderableListView.builder`, a lazy row
  grid) and MUST NOT build a `Column` of every row.
- **FR-002**: The next page MUST be requested 600 dp before the end of a list, at most one request at a time, and
  never after the last page.
- **FR-003**: A row listed twice MUST show once.
- **FR-004**: A failed page MUST keep the rows already shown and offer an inline retry.
- **FR-005**: Pull-to-refresh MUST reset to the first page and replace the rows only once it arrives.
- **FR-006**: Each list MUST seed its first frame from what was already read this run (the drawer keeps its rows
  across opens, a refresh replaces them only when the reply arrives), so a page opens with data and no spinner.
- **FR-007**: `GET /sessions/page?limit=&cursor=&archived=` MUST return `{items, next_cursor}`, newest activity
  first, without turns, with the same title rule as the drawer (Sora's title, else the first thing said, 60 chars).
- **FR-008**: `GET /sessions/{id}/page?limit=&cursor=` MUST return one talk's turns newest-first a page at a time.
- **FR-009**: `GET /automations/runs/page?limit=&cursor=` MUST page the run inbox through its whole history.
- **FR-010**: Cursors MUST be keyset positions (the last row read), so an insert while the user reads neither
  repeats nor hides a row.
- **FR-011**: The existing whole-map routes (`GET /sessions`, `GET /automations/runs`, `GET /memos`,
  `GET /finance`, `GET /notes`) MUST keep their shape: the Rust core reads `/sessions` whole.
- **FR-012**: Chat history MUST build its newest 40 turns and reveal 40 more as the user scrolls up, anchored.
- **FR-013**: Done to-dos and notes MUST reveal their rows a page at a time; the masonry became a lazy row grid.
- **FR-014**: Every new user-facing text MUST exist in all four locales.

### Key Entities

- **Page**: `{items, next_cursor}`; `next_cursor` null at the end.
- **Cursor**: `key|id` for a list sorted by `(key, id)`; a count of turns read for one talk.
- **Paged list (client)**: the rows read so far, the next cursor, one in-flight request, a failed flag, a seeded
  first frame.

## Success Criteria *(mandatory)*

- **SC-001**: A drawer of 120 conversations opens with a page (≤30 rows) instead of every talk and its turns.
- **SC-002**: A 500-row list builds only the visible rows (verified by the widget tests).
- **SC-003**: No duplicate row while paging through an insert (server test).
- **SC-004**: One request per page: a fast scroll never sends two requests for the same cursor (unit test).
- **SC-005**: A page failure never empties a list that already has rows (unit test).

## Assumptions

- Notifications: the app has no notifications page yet; the automation run inbox is its only list, and it is the
  one paged here. A future notifications page uses the same paged run endpoint.
- Notes, finance and to-dos are one sealed document per account (≤1 MB) that the Rust core reads and writes whole;
  the server cannot slice them without a real table, so those lists page on the client over what the page already
  loaded. Only the two growing endpoints (talks and run history) got new server routes.
- The chat's older messages are already in the hub's `session` event: the app pages the display (no network) so a
  long talk renders a window at a time. `GET /sessions/{id}/page` exists for a leaner open that the hub can adopt.
- Page size: 30 rows (server, clamped 1..100), 40 turns (chat), 40 rows (done to-dos).
