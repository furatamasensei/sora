# Feature Specification: Google file picker and Google Forms

**Feature Branch**: `028-google-picker-forms`
**Created**: 2026-12-04
**Status**: Draft
**Input**: Google integrations without restricted scopes: a picker that gives Sora access to a file the user chooses from their own Drive, and Google Forms as a new integration (create, edit, share, read responses). Gmail stays send-only. The owner cannot afford Google's restricted-scope security assessment and needs the app useful without it.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Work on one of my own Drive files (Priority: P1)

The user has a spreadsheet or document in their Drive that Sora did not create. From Sora they choose "Pick from Drive", select that file in Google's own file chooser, and from then on can ask Sora to read it or change it ("fill in this month's column", "fix the typos in this doc"). Sora works on the original file, not a copy.

**Why this priority**: Today Sora can only touch files it created, so the user's existing work is out of reach; this is the main reason the integrations feel useless.

**Independent Test**: Pick an existing document in Drive, ask Sora to summarise it, then ask for an edit, confirm, and see the change in the original file in Drive.

**Acceptance Scenarios**:

1. **Given** Docs, Sheets or Drive is connected, **When** the user picks a file they own, **Then** Sora confirms it has the file (name and link) and can read it at once without asking for confirmation.
2. **Given** a picked file, **When** the user asks for a change, **Then** Sora shows the change as a plan with Konfirmasi / Batal, and only after Konfirmasi is the original file changed.
3. **Given** a file the user did not pick and Sora did not create, **When** the user asks Sora about it by name, **Then** Sora says it cannot reach that file and offers the picker.

---

### User Story 2 - Create a shareable form or quiz (Priority: P1)

The user asks "make me a questionnaire about customer satisfaction, 5 questions" or "make a 10-question quiz on photosynthesis". Sora proposes the form (title, questions, question types, for a quiz the right answers and points), the user confirms, and Sora returns a link anyone can open to fill it in.

**Why this priority**: New, self-contained value that works for every user without any Google review.

**Independent Test**: Ask for a short questionnaire, confirm, open the returned link in a private browser window and submit an answer.

**Acceptance Scenarios**:

1. **Given** Forms is connected, **When** the user asks for a form, **Then** Sora shows the planned title and questions as a plan before anything is created.
2. **Given** the plan is confirmed, **When** the form is created, **Then** Sora replies with the respondent link and the edit link.
3. **Given** a quiz request, **When** it is created, **Then** each question carries its correct answer and points so respondents get a score.

---

### User Story 3 - Edit a form and read its responses (Priority: P2)

Later the user asks "add a question about price to that form", "how many people answered?", "summarise the answers". Sora edits the form after confirmation and reads the responses without confirmation.

**Why this priority**: Makes forms a living tool rather than a one-off; depends on Story 2.

**Independent Test**: With a form that has two submitted responses, ask Sora for a summary and check the counts; ask for a new question, confirm, see it in the form.

**Acceptance Scenarios**:

1. **Given** a form Sora created, **When** the user asks how many responded, **Then** Sora gives the count and a summary of the answers.
2. **Given** a form Sora created, **When** the user asks to add, change or remove a question, **Then** the change runs only after Konfirmasi.
3. **Given** reading responses is not permitted by the access Sora holds, **When** the user asks for responses, **Then** Sora says plainly it cannot read them yet instead of failing silently or asking for wider access.

### Edge Cases

- The user cancels the picker: nothing changes, Sora says no file was picked.
- The picked file is later deleted or the user removes Sora's access in Drive: Sora says it can no longer reach the file and offers to pick it again.
- The picked file is of a kind Sora cannot edit (a PDF, an image): Sora can describe it and save copies, but says it cannot edit it in place.
- A form with no responses yet: Sora says nobody has answered.
- The user asks for a form or file action while the integration is not connected: Sora says which integration to connect.
- The connection expired: Sora asks the user to reconnect in Integrations (existing behaviour).

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Users MUST be able to choose one or more of their own Drive files from inside Sora using Google's own file chooser, on the phone and on the computer.
- **FR-002**: A chosen file MUST become readable and editable by Sora as the original file (no copy), and stay so until the user removes access.
- **FR-003**: Sora MUST remember chosen files so the user can later refer to them by name.
- **FR-004**: Reading a chosen file, a form or its responses MUST NOT require confirmation.
- **FR-005**: Every change (editing a file, creating or editing a form, sending an email, deleting anything) MUST go through the existing Konfirmasi / Batal plan and run exactly once after confirmation.
- **FR-006**: Users MUST be able to connect Google Forms as a new integration on the Integrations page, with its own product logo.
- **FR-007**: Sora MUST create forms with a title, description and questions of the common types (short answer, paragraph, multiple choice, checkboxes, dropdown, linear scale, date), and quizzes with correct answers and points.
- **FR-008**: After creating a form, Sora MUST return the link respondents use and the link to edit it.
- **FR-009**: Sora MUST add, change, reorder and remove questions of a form it created.
- **FR-010**: Sora MUST read the responses of a form it created and summarise them (count, per-question breakdown, free-text highlights).
- **FR-011**: The app MUST NOT request any Google access Google classifies as restricted (no reading or managing Gmail, no access to the whole Drive). Gmail stays send-only; Calendar and Sheets keep today's access.
- **FR-012**: If an action needs access the app does not hold, Sora MUST tell the user plainly what it cannot do, never silently widen the access it asks for.

### Key Entities

- **Picked file**: a Drive file the user chose; name, link, kind (document, spreadsheet, form, other), when it was picked.
- **Form**: a Google Form Sora created; title, questions, whether it is a quiz, respondent link, edit link.
- **Form response**: one submission; time, answers per question, score for a quiz.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A user can go from "Pick from Drive" to Sora reading the chosen file in under 30 seconds.
- **SC-002**: A user can go from asking for a questionnaire to holding a shareable link in under 1 minute, including the confirmation.
- **SC-003**: 100% of changes to files and forms happen only after the user confirms; 0 changes run without it.
- **SC-004**: The app's Google consent screen lists no restricted access, so it can be published after Google's standard (free) verification.
- **SC-005**: For a form with responses, Sora's reported response count matches the form's own count every time.

## Assumptions

- The existing integrations sign-in, the per-integration connect flow and the Konfirmasi plan are reused as they are.
- Google's file-scoped access (the one Sora already uses for its own files) also covers files the user picks with Google's chooser and forms Sora creates; reading form responses under it is to be verified during planning (FR-012 covers the case where it is not).
- Picking happens in Google's web chooser, which the phone opens in-app or in the browser; a native Android Drive chooser is not required.
- Gmail reading, Drive-wide search and Calendar changes are out of scope for this feature.
