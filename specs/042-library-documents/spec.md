# Feature Specification: Library Documents

**Feature Branch**: `042-library-documents`
**Created**: 2026-12-12
**Status**: Draft
**Input**: Library gets a third tab "Dokumen" listing the Google files Sora itself created for the account
(Sheets, Docs, Slides, Forms), newest first, paged as it scrolls. Files the owner only opened by link or picked are
not shown. Tapping a file opens the app's own viewer. The list refreshes after Sora creates a file in chat.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - See the files Sora made (Priority: P1)

The owner asked Sora for a spreadsheet, a document, a deck or a form in chat. Later they open Library, choose the
Dokumen tab and find every file Sora made, newest first, with its type, name and the day it was made.

**Why this priority**: today a file Sora made can only be found again by scrolling back through old chats or
searching Google Drive.

**Independent Test**: have Sora create one spreadsheet and one document, open Library → Dokumen: both are listed,
newest first, each with its type icon, name and date.

**Acceptance Scenarios**:

1. **Given** Sora created a spreadsheet and then a document, **When** the owner opens Dokumen, **Then** the document
   is listed first and the spreadsheet second.
2. **Given** the owner only opened a spreadsheet by link or picked a file in the Drive picker, **When** they open
   Dokumen, **Then** that file is not listed.
3. **Given** more files than one page holds, **When** the owner scrolls to the end, **Then** older files load.

---

### User Story 2 - Open a file from the list (Priority: P1)

The owner taps a file in Dokumen and sees it in the app: a spreadsheet in the app's sheet viewer, any other file with
its title and a button that opens it in Google.

**Why this priority**: the list is only useful if a file opens from it.

**Independent Test**: tap a spreadsheet in Dokumen: its cells show in the sheet viewer; tap a document: its title
shows with the open-in-Google button, which opens the file in Google.

**Acceptance Scenarios**:

1. **Given** a spreadsheet in Dokumen, **When** the owner taps it, **Then** the app's sheet viewer opens on it.
2. **Given** a document, deck or form in Dokumen, **When** the owner taps it, **Then** the viewer opens with the file's
   name and the open-in-Google button.

---

### User Story 3 - The list follows chat (Priority: P2)

While Library is open (side by side on a wide window, or left open on the phone), Sora creates a file in chat; the
Dokumen list shows it without the owner refreshing.

**Independent Test**: confirm a plan that creates a spreadsheet; Dokumen shows it at the top within a few seconds.

**Acceptance Scenarios**:

1. **Given** Dokumen was opened before, **When** Sora finishes creating a file in chat, **Then** the file is at the top
   of the list the next time the owner looks at it, without a manual refresh.

### Edge Cases

- No files made by Sora yet: an empty state says Sora's documents appear here.
- Google not connected (or disconnected): the files Sora made stay listed from what the account remembers; the
  viewer shows its usual reconnect or unreachable message when the file cannot be read.
- A file the owner deleted in Google: it stays listed; opening it shows the viewer's unreachable message.
- Offline: the last list read is shown; nothing is lost.
- A file opened by link that Sora made earlier keeps its Sora origin and stays listed.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Library MUST show a third tab, "Dokumen", after Gambar and Presentasi.
- **FR-002**: Dokumen MUST list only the Google files Sora created for the account (spreadsheets, documents,
  presentations, forms); files only opened by link or picked by the owner MUST NOT be listed.
- **FR-003**: The list MUST be ordered newest first and load older files a page at a time as the owner scrolls.
- **FR-004**: Each entry MUST show the file type's icon, the file's name and the day it was made.
- **FR-005**: Tapping an entry MUST open the app's viewer for that file: the sheet viewer for a spreadsheet, the
  viewer header with the open-in-Google action for any other type.
- **FR-006**: The list MUST refresh after Sora finishes creating a file in chat.
- **FR-007**: The list MUST come from the account (one source for phone, desktop and web), not from one device.
- **FR-008**: An empty list MUST show an empty state.
- **FR-009**: Only the signed-in account's own files are listed; signing out forgets the list on the device.

### Key Entities

- **Document**: a Google file Sora made for the account: id, type (sheets, docs, slides, forms), name, link, when it
  was made.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Every file Sora creates appears in Dokumen, 100% of the time, newest first.
- **SC-002**: The owner reaches any file Sora made in at most 3 taps from the app's main screen.
- **SC-003**: Dokumen shows its last list instantly on reopening; a new file appears within 5 seconds of Sora
  finishing it.
- **SC-004**: No file the owner only opened or picked ever appears in Dokumen.

## Assumptions

- The account already remembers each Google file Sora touches, with its type, name, link, when it was made and
  whether Sora made it or the owner brought it; Dokumen reads that record and stores nothing new.
- Docs, Slides and Forms have no in-app viewer yet; they open with the viewer header and the open-in-Google action,
  as a file card in chat does today. Presentations also stay in the Presentasi tab.
- Removing a file from the list or deleting it in Google is out of scope.
