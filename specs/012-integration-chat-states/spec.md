# Feature Specification: Integration States, Plans and Results in Chat

**Feature Branch**: `012-integration-chat-states`
**Created**: 2026-12-03
**Status**: Draft
**Input**: When Sora uses a Google integration (Sheets, Docs, Drive, Gmail, Calendar), the chat shows what it is doing step by step (connecting, reading, working, finishing), like the existing "Sora sedang mendengarkan". Before any change to a file or anything sent, Sora shows a plan card (the file, numbered steps, Batal / Konfirmasi) and changes nothing until the owner confirms. After the work the reply shows a summary and, for Google Sheets, an interactive sheet view of the changed tab, so the owner can check and edit the result without leaving Sora. Sora can edit the owner's existing spreadsheets (e.g. "Laporan Kas Rina"): duplicate a tab as a template, rename, update cells. Results open in Sora's own viewer panel: on the right of the chat on a wide screen, as a page of its own on a phone. Visual reference: the owner's screenshots of Gemini's Workspace plan card and Sheets panel. Owner decisions: access to the owner's spreadsheets, each file named by its link the first time (searching Drive by name needs a restricted Google permission with a yearly security assessment) and remembered by name after; confirmation on every file change; the panel is drawn by the app itself from the sheet's data (Google blocks signing in to a Google account inside embedded browsers, so the real editor cannot be embedded).

## User Scenarios & Testing *(mandatory)*

### User Story 1 - See what Sora is doing with a tool (Priority: P1)

The owner asks something that needs an integration ("tambah baris di sheet payroll"). While Sora works, the reply shows a live line that names the tool and the phase: connecting to it, reading, working, finishing. It changes as Sora moves on and disappears into the answer when done. The owner never waits on a generic "Working on it…" without knowing what is happening.

**Why this priority**: Integration calls take seconds; today the owner sees one generic line for all of them. This is the smallest slice that makes the work visible, and every other story builds on it.

**Independent Test**: With Sheets installed, ask Sora to read a spreadsheet: the reply shows "Menghubungkan ke Google Sheets", then "Membaca …", then the answer.

**Acceptance Scenarios**:

1. **Given** a tool is installed, **When** Sora starts using it, **Then** the reply shows the tool's name and the phase "menghubungkan".
2. **Given** Sora reads from the tool, **When** the read runs, **Then** the line says it is reading and which file, when there is one.
3. **Given** Sora changes something, **When** the change runs, **Then** the line says it is working; when the last step ends it says it is finishing, then the answer replaces the line.
4. **Given** a step fails, **When** the reply ends, **Then** the line is gone and the answer says plainly what did not work, never a code or service error.

---

### User Story 2 - Approve a plan before anything changes (Priority: P1)

Before Sora writes, edits, deletes, shares or sends anything through an integration, the reply shows a plan card: the tool's icon, what kind of change it is, the file name (tappable, opens the file), and numbered steps in plain words (e.g. "Duplikasi tab November 2026 menjadi Desember 2026", "Isi baris 1: 1 Desember | Regular Class Meeting | …"). Two buttons: Batal and Konfirmasi. Nothing changes until Konfirmasi. Batal ends it with nothing changed. The owner can also answer in words ("ganti barisnya jadi 3 seat") and Sora shows a new plan.

**Why this priority**: The owner decided every change needs consent; this replaces today's text-only approval for email and extends it to every file change.

**Independent Test**: Ask Sora to add two rows to a spreadsheet: a plan card appears and the sheet is unchanged; tap Batal: still unchanged; ask again and tap Konfirmasi: the rows appear.

**Acceptance Scenarios**:

1. **Given** a request that changes a file or sends something, **When** Sora is ready, **Then** a plan card appears and the file is unchanged.
2. **Given** a plan card, **When** the owner taps Konfirmasi, **Then** Sora carries out exactly the listed steps and the card shows it was confirmed; its buttons no longer act.
3. **Given** a plan card, **When** the owner taps Batal, **Then** nothing changes, the card shows it was cancelled, and Sora says so in one line.
4. **Given** a plan card, **When** the owner types or says a change instead, **Then** the old card can no longer be confirmed and Sora shows a new plan.
5. **Given** a request that only reads, **When** Sora answers, **Then** no plan card is shown.
6. **Given** voice mode, **When** a plan is ready, **Then** Sora reads a short version aloud and "ya"/"konfirmasi" confirms, "batal"/"jangan" cancels.

---

### User Story 3 - Work on the owner's existing spreadsheets (Priority: P2)

The owner pastes the link of a spreadsheet they already have, or names one Sora has worked on before ("file Laporan Kas Rina"). Sora opens it, reads its tabs, and can duplicate a tab as a template, rename a tab, clear rows, and write cells, all inside that file, never as a local copy.

**Why this priority**: The owner's real workflow (monthly payroll from last month's template) lives in existing files; today Sora can only touch files it created.

**Independent Test**: With Sheets reconnected under the new permission, paste the file's link and ask "buat tab Desember 2026 dari template November 2026": after Konfirmasi the new tab exists in that file with November's formulas and no November attendance rows.

**Acceptance Scenarios**:

1. **Given** Sheets is installed with the old, narrower permission, **When** the owner asks about an existing file, **Then** Sora says the tool needs reconnecting for that, and the Integrasi page shows Sheets as needing reconnection.
2. **Given** the owner names a spreadsheet Sora has not worked on, **When** Sora looks it up, **Then** it asks for the file's link and changes nothing.
3. **Given** a link Sora cannot open (not a spreadsheet, or not shared with the owner's account), **When** Sora tries it, **Then** it says so plainly and changes nothing.
4. **Given** a confirmed plan to duplicate a tab, **When** it runs, **Then** the copy keeps the template's formulas and formatting and is placed in the same file.
5. **Given** a file Sora worked on before, **When** the owner names it later (also on another device), **Then** Sora finds it without the link.

---

### User Story 4 - Check and fix the result in the viewer panel (Priority: P2)

After a confirmed change to a spreadsheet, the reply ends with a summary of what changed and a file card; the viewer panel opens on its own (on the right of the chat on a wide screen, as a new page on a phone) and shows the changed tab as a grid: column letters, row numbers, the cells' values and the header formatting it can show (bold, fill colour), and the file's tabs at the bottom. The panel has the file title, a saved indicator, expand to full screen, open in Google Sheets, and close. The owner can scroll, switch tabs, and edit a cell's value right there; the edit is saved to the file.

**Why this priority**: It lets the owner verify Sora's work without leaving the chat, but the plan, the change and the summary already deliver the outcome without it.

**Independent Test**: After a confirmed change, the panel shows the new tab's cells; editing a cell in the panel shows the edit in Google Sheets on another device within seconds.

**Acceptance Scenarios**:

1. **Given** a confirmed change to a spreadsheet, **When** the reply finishes, **Then** a summary lists what changed and the panel opens on the changed tab.
2. **Given** the panel on a wide screen, **When** the owner taps expand, **Then** it fills the window; collapsing puts it back beside the chat. On a phone the panel is already a page, and back returns to the chat at the same place.
3. **Given** the panel, **When** the owner taps open, **Then** the file opens in the Google Sheets app or browser.
4. **Given** the owner edits a cell in the panel, **When** they finish typing, **Then** the value is saved to the file and the saved indicator shows it; a failed save keeps the old value and says so plainly.
5. **Given** a cell holds a formula, **When** the owner views it, **Then** the panel shows its computed value, and editing it replaces the formula only after the owner confirms that.
6. **Given** the owner closes the panel, **When** they scroll back later, **Then** the reply's file card opens it again.

---

### Edge Cases

- The owner leaves the plan card unanswered and asks something else: the card stays unconfirmable after a new request; confirming later needs a new plan.
- The file changed between the plan and Konfirmasi (someone edited it): Sora re-reads before writing and, if a step no longer fits (tab renamed, rows gone), stops and shows a new plan.
- A multi-step plan fails halfway: the reply lists which steps were done and which were not; done steps are not repeated silently.
- The grant was withdrawn in the Google account: the phase line ends, the answer says the tool needs reconnecting, and the Integrasi page shows it.
- The owner confirms twice (double tap): the change runs once. A plan is confirmed on the device that made it; the same card seen on another device says so and cannot be confirmed there.
- The chat is reopened later: plan cards keep their final state (confirmed / cancelled / expired), file cards reopen the panel.
- A computer (desktop app): phases, plan cards, summaries and the sheet panel work the same.
- A very large tab: the panel shows the used range only and loads more rows as the owner scrolls.
- Data from another spreadsheet: Sora links it live with a cross-file reference instead of pasting a copy, unless the owner asks for a copy. The first time two files are linked Google needs the owner to allow access once in Google Sheets: the reply and the panel say so and offer to open the file there.
- A written cell comes back different from the plan (Google read "1/12/2026" as a date, a formula shows #REF!): the summary says what the cell actually holds and names the cell; it never claims the planned value.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: While an integration is in use, the reply MUST show the tool's name and the current phase: connecting, reading, working, finishing.
- **FR-002**: The phase line MUST name the file when the step concerns one, and MUST end when the reply ends, success or not.
- **FR-003**: Every write, edit, delete, share or send through an integration MUST be preceded by a plan card; nothing MUST change before the owner confirms it.
- **FR-004**: A plan card MUST show the tool, the kind of change, the file name (opening the file when tapped) and numbered steps in plain Indonesian.
- **FR-005**: Konfirmasi MUST run exactly the listed steps, once, even if pressed twice; only the device that made the plan can confirm it.
- **FR-006**: Batal, a new request, or a changed instruction MUST make the card unconfirmable; Batal MUST change nothing.
- **FR-007**: Read-only requests MUST NOT show a plan card.
- **FR-008**: In voice mode a plan MUST be readable aloud in short form and confirmable or cancellable by voice.
- **FR-009**: Sora MUST open an existing spreadsheet from its link and, after confirmation, duplicate a tab within the same file, rename a tab, clear a range, and write cells.
- **FR-010**: Sora MUST remember the spreadsheets it worked on (name and link, per account, on every device) and find them by name; a name it does not know MUST lead to asking for the link.
- **FR-011**: Sheets MUST ask Google for access to the owner's spreadsheets; an account installed with the narrower permission MUST be shown as needing reconnection for existing-file requests.
- **FR-012**: After a confirmed spreadsheet change, the reply MUST show a summary and a file card, and the viewer panel (beside the chat on a wide screen, its own page on a phone) MUST open that file on the changed tab: grid with column letters and row numbers, computed values, bold and fill colour, the file's tabs, title, saved indicator, expand, open in Google Sheets, and close.
- **FR-013**: The owner MUST be able to edit a cell's value in the panel and have it saved to the file; replacing a formula MUST be confirmed first; a failed save MUST keep the old value and say so plainly.
- **FR-014**: Plan cards and file cards MUST keep their final state when the chat is reopened; a file card MUST reopen the panel.
- **FR-015**: Gmail sending MUST use the same plan card (recipient, subject, body summary) in place of today's text approval.
- **FR-016**: All new text MUST exist in the four app languages; errors MUST be plain words, never codes, URLs or service errors.
- **FR-017**: Sora MUST work on the owner's file directly: data from another spreadsheet is referenced live (a cross-file reference the sheet keeps up to date), and a copy is made only when the owner asks for one. When Google needs the one-time access between two files, Sora and the panel MUST say so plainly and offer to open the file in Google Sheets.
- **FR-018**: After a confirmed change Sora MUST read the changed ranges and tabs back from the file and check them: each written cell holds what the plan wrote (value or formula), new or renamed tabs exist, cleared ranges are empty, and no changed cell shows an error. The summary MUST state only these checked facts and MUST name every mismatch and error cell; nothing is claimed that was not read back.
- **FR-019**: Every number Sora states about a file MUST come from a cell it read or from a formula the sheet computed; a calculation the file does not hold MUST be done by a deterministic calculator, never by the model's own arithmetic.
- **FR-020**: The viewer panel MUST show the whole used range (every column, rows loaded as the owner scrolls), the cells' effective formatting including conditional formatting (fill, text colour, bold, italic, alignment), pivot table results as cells, and the tab's charts (bar, column, line, area, pie drawn in the app; any other chart type shown as a named placeholder that opens Google Sheets); after a cell edit the visible cells reload so dependent cells show their new values.

### Key Entities

- **Integration step**: one thing Sora does with a tool; tool, phase, optional file name.
- **Plan**: the proposed change; tool, kind of change, file (name, link), ordered steps, state (waiting, confirmed, cancelled, expired), the request it belongs to.
- **Result**: what a confirmed plan did; summary lines, the file and the tab to open, and which steps succeeded.
- **Known file**: a spreadsheet Sora worked on for the account; name, link, last used.
- **Check**: what was read back after a confirmed change; per changed range the planned and the stored content, the error cells, and whether tabs exist; the source of the summary lines.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: In every integration reply, the owner sees the tool and phase within 1 second of Sora starting to use it.
- **SC-002**: 0 file changes or sends happen without a confirmed plan, across a test run of every write action of every tool.
- **SC-003**: The owner's monthly payroll task (duplicate last month's tab, set the period, add the month's first rows) is done from one request plus one confirmation, with no manual step in Google Sheets.
- **SC-004**: After a spreadsheet change, the owner can see the changed tab inside the chat within 5 seconds of the reply ending, and a cell edited there shows in Google Sheets within 5 seconds.
- **SC-005**: Double-confirming a plan (double tap, or a tap on another device) produces exactly one change in 100% of trials.

## Assumptions

- The panel is not the Google editor: it shows values and the formatting listed in FR-012 (not charts, merged-cell drawing, conditional formats or data validation menus); "open in Google Sheets" covers the rest. Google has blocked signing in to Google accounts inside embedded browsers since 4 January 2021 (Google developer guidance, August 2020), which rules out embedding the real editor.
- Full spreadsheet access is a sensitive Google permission: the app stays in testing (named test users) until Google's verification passes; that review is outside this feature.
- Docs, Drive and Calendar get phases and plan cards (US1, US2). The viewer panel is built here as the place any file can open, with the spreadsheet viewer only; a browser, PDF and document viewers are later features in the same panel.
- Calendar changes made through the Agenda (Sorarin's own storage, when Calendar is not installed) are not integration changes and need no plan card.
- Existing installs keep working for files Sora created until the owner reconnects Sheets.
