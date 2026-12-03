# Feature Specification: Session archive and delete

**Feature Branch**: `feat/devtools-archive`

**Created**: 2026-12-03

**Status**: Implemented

**Input**: User description: "Archived and removable conversations in the drawer's session list, an Archive page,
and core keeps the archived flag while Sora keeps reading archived talks."

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Archive a conversation (Priority: P1)

From the drawer's conversation list the user long-presses a conversation (on a wide window: the trailing menu) and
chooses Archive. The conversation leaves the list at once and a snackbar offers Undo. No confirmation is asked.

**Why this priority**: The list is the main way around past talks; decluttering must be one gesture and reversible.

**Independent Test**: Archive a stored conversation and verify it leaves the drawer, the snackbar appears, and Undo
brings it back.

**Acceptance Scenarios**:

1. **Given** a stored conversation, **When** the user archives it, **Then** it disappears from the drawer and a
   snackbar with Undo shows.
2. **Given** the Undo snackbar, **When** the user taps Undo, **Then** the conversation is active in the drawer
   again.
3. **Given** an archived conversation, **When** Sora is asked about earlier talks, **Then** `sesi_lama` can still
   read it.

---

### User Story 2 - Delete a conversation (Priority: P2)

Choosing Delete asks for confirmation with a red destructive button. Deleting removes the conversation from
`/sessions` on every device. Deleting the open conversation starts a new chat.

**Why this priority**: Destructive and irreversible, so it needs a deliberate second step.

**Independent Test**: Delete a conversation, confirm it is gone from `/sessions` and the drawer; delete the open
one and verify the chat resets.

**Acceptance Scenarios**:

1. **Given** the action sheet, **When** Delete is chosen, **Then** a confirmation dialog appears with a red
   destructive button.
2. **Given** the confirmation, **When** the user confirms, **Then** the conversation is removed from the account's
   stored sessions and the drawer.
3. **Given** the open conversation, **When** the user deletes it, **Then** a new chat starts.
4. **Given** the confirmation, **When** the user cancels, **Then** nothing changes.

---

### User Story 3 - The Archive page (Priority: P3)

A row at the end of the drawer's conversation list and a row in Settings open an Archive page listing archived
conversations. Each can be opened, restored (unarchived) or deleted with confirmation.

**Why this priority**: Archived talks must stay reachable without cluttering the drawer.

**Independent Test**: Open Archive from the drawer and from Settings; open, restore and delete rows.

**Acceptance Scenarios**:

1. **Given** archived conversations, **When** the user opens Archive, **Then** they are listed newest first.
2. **Given** an archived row, **When** the user restores it, **Then** it leaves the Archive page and returns to the
   drawer.
3. **Given** an archived row, **When** the user opens it, **Then** its conversation shows on home.
4. **Given** no archived conversations, **When** the user opens Archive, **Then** an empty message shows.

### Edge Cases

- Offline: archiving/deleting fails; the list stays as it was and a plain failure message shows.
- Core saves a continued talk after it was archived: the archived flag survives.
- Pruning: archived sessions age by last activity exactly like active ones; they are not pruned earlier.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Long-press (and, on a wide window, a trailing menu) on a stored conversation MUST offer Archive and
  Delete.
- **FR-002**: Archive MUST set `archived: true` on the stored session, hide it from the drawer and show an undo
  snackbar without asking for confirmation.
- **FR-003**: Undo MUST restore the conversation to the drawer.
- **FR-004**: Delete MUST ask for confirmation with a red destructive button, then remove the session from
  `/sessions`.
- **FR-005**: Deleting the currently open conversation MUST start a new chat.
- **FR-006**: An Archive page at `/archive` MUST be reachable from the end of the drawer's conversation list and
  from Settings, listing archived conversations only.
- **FR-007**: Each archived conversation MUST be openable, restorable (unarchived) and deletable with confirmation.
- **FR-008**: Archived conversations MUST stay readable by `sesi_lama`.
- **FR-009**: Core's session save MUST keep an existing `archived` flag when it rewrites a conversation.
- **FR-010**: Core's pruning MUST treat archived sessions by last activity, never earlier than others.
- **FR-011**: The server MUST accept the optional `archived` boolean when validating a stored session.

### Key Entities

- **Stored session**: the account's conversation object under `/sessions`: `started`, `updated`, `device`,
  `title`, `turns`, plus optional `archived`.
- **Session summary**: what the app lists: id, title, last activity, device, archived.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Archiving takes one gesture plus one tap, and leaves the drawer immediately.
- **SC-002**: A deleted conversation is gone on every device after the next read.
- **SC-003**: 100% of continuations of an archived talk keep `archived: true`.
- **SC-004**: Archived talks remain readable through `sesi_lama`.

## Assumptions

- Archive is account data (the flag lives in the stored session), so it follows the account across devices.
- The conversation list uses the same server map as core; no new endpoint is introduced.
- An archived conversation can still be continued if opened from the Archive page; the next turn re-saves it with
  the flag intact.
