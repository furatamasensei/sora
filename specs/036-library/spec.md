# Feature Specification: Library

**Feature Branch**: `feat/library`

**Created**: 2026-12-06

**Status**: Draft

**Input**: Owner's request: a Library menu in the sidebar holding a photo grid of the pictures Sora drew, with tap,
pinch, swipe, download and share; 2 columns, no captions, 8px gap, rounded corners.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - See the pictures Sora drew (Priority: P1)

The owner opens the drawer, taps Library, and sees the pictures Sora drew for them as a two-column grid, newest
first, each a rounded thumbnail with no caption. Scrolling to the end loads older ones.

**Why this priority**: without the grid the page has no reason to exist.

**Independent Test**: an account with drawn pictures signs in, opens Library, and every picture it drew is in the
grid once, newest first.

**Acceptance Scenarios**:

1. **Given** an account with drawn pictures, **When** it opens Library, **Then** the grid shows them newest first, two per row.
2. **Given** a grid longer than one page, **When** the owner scrolls near the end, **Then** older pictures load in place.
3. **Given** a grid whose first page is still loading, **Then** a loader shows; **Given** the load failed, **Then** a retry shows.
4. **Given** an account that never drew a picture, **Then** the page says how to make one.

---

### User Story 2 - Look at one picture (Priority: P2)

A tap opens the picture whole on a black screen; pinch zooms; swiping moves to the next or previous picture.

**Why this priority**: the grid is thumbnails; seeing the picture is the point.

**Independent Test**: open the first picture, pinch to 4x, swipe to the next; the counter follows.

**Acceptance Scenarios**:

1. **Given** the grid, **When** the owner taps a thumbnail, **Then** that picture opens whole with its position in the set.
2. **Given** an open picture, **When** the owner pinches, **Then** it zooms up to 4x.
3. **Given** an open picture, **When** the owner swipes, **Then** the next or previous picture shows.

---

### User Story 3 - Keep or send it (Priority: P3)

The open picture offers Save (to the phone's gallery) and Share; each says plainly whether it worked.

**Why this priority**: a picture the owner cannot take away is not useful.

**Independent Test**: save a picture, find it in the gallery; share it, pick a target, see the picture arrive.

**Acceptance Scenarios**:

1. **Given** an open picture, **When** the owner taps Save and allows the gallery, **Then** the picture lands in the gallery and a confirmation shows.
2. **Given** Save denied or failed, **Then** a plain Indonesian line says it was not saved.
3. **Given** Share, **Then** the phone's share sheet opens with the picture attached.
4. **Given** the picture cannot be loaded, **Then** a plain line says so; Save and Share do nothing.

## Edge Cases

- A picture already saved twice: saving again is allowed (the gallery keeps both) and says it worked.
- Offline: the first page fails with a retry; pictures already fetched this run still draw.
- A picture whose bytes are gone on the server: the tile shows the broken-photo icon, never a crash.
- The library grows past one page while the owner watches: nothing duplicates (rows are keyed by id).

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The drawer MUST offer Library, between Finance and the stored conversations, and mark it while open.
- **FR-002**: Library MUST show only pictures Sora drew for that account, newest first, two per row, gap 8, rounded corners, no caption or filename.
- **FR-003**: The grid MUST load older pictures as it is scrolled, without duplicates, and offer a retry when a page fails.
- **FR-004**: Library MUST show how to get a picture when it is empty.
- **FR-005**: A tap MUST open the picture whole, pinch MUST zoom to 4x, and swiping MUST move through the grid's set.
- **FR-006**: The open picture MUST offer Save to the phone's gallery and Share through the phone's share sheet.
- **FR-007**: Save and Share MUST report success and failure in plain Indonesian.
- **FR-008**: Every picture MUST be read only by its account.
- **FR-009**: The Library label MUST exist in the app's four languages.

### Key Entities

- **Library picture**: a picture Sora drew, identified by its attachment id, with when it was drawn.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: 100% of the account's drawn pictures appear once in the grid, newest first.
- **SC-002**: The first page draws within 2 seconds on a normal connection.
- **SC-003**: Save reaches the phone's gallery in 99 of 100 attempts with permission granted.
- **SC-004**: 0 pictures from another account appear in a Library.

## Assumptions

- The pictures are the attachments Sora already stores; the server only needs to mark them as drawn.
- Uploaded images (notes, receipts) are out of the Library for now.
- Desktop and web keep the page; only Android has a gallery to save into, so Save reports failure elsewhere.
