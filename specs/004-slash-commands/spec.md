# Feature Specification: Slash commands in the chat composer

**Feature Branch**: `004-slash-commands` | **Created**: 2026-11-30 | **Status**: Approved in chat (sub-project 2 of 3)

## User Scenarios & Testing

### User Story 1 - Shortcut to a feature (P1)

Typing "/" in the composer shows the commands with an icon and a short line each, filtered as the user types.
Picking `/catat` puts it as a chip at the left of the field; the user types "25rb bakso" and sends. Sora records it
in Keuangan, never as a to-do or note.

**Acceptance**:
1. "/" shows the list; "/ca" narrows it to `/catat`, `/catatan`, `/cari`.
2. A picked command shows as a removable chip; sending sends "/catat 25rb bakso".
3. A feature command makes Sora use that feature first, every time.
4. A phone-only command (`/telepon`, `/pesan`, `/putar`, `/arah`, `/alarm`) is not listed on the desktop; typed there
   anyway, Sora answers plainly that it works on the phone.

### User Story 2 - App action (P2)

`/baru` starts a new conversation at once, without sending anything to Sora.

## Requirements

- **FR-001**: Commands: `/catat` (Keuangan), `/todo` (To-do), `/catatan` (Catatan), `/jadwal` (Kalender), `/alarm`
  (alarm, phone), `/cari` (web), `/tempat` (places nearby), `/ringkas` (summarise a page or attachment, hint only),
  `/pesan` (reply to a message, phone), `/telepon` (call, phone), `/putar` (music, phone), `/arah` (navigation,
  phone), `/baru` (new conversation, app).
- **FR-002**: Typing "/" at the start of an empty field shows the list above the composer, filtered by what follows.
- **FR-003**: A picked feature command shows as a chip; the message is sent as "/command text".
- **FR-004**: A feature command forces Sora's first step to that feature's tool; when the tool is not on this device
  Sora is not forced and tells the user plainly.
- **FR-005**: `/baru` runs in the app (new conversation) and sends nothing.
- **FR-006**: One mapping of commands to tools, shared by phone and desktop.

## Success Criteria

- **SC-001**: 100% of `/catat` messages are recorded with Keuangan (never another tool first).
- **SC-002**: The command list appears within one frame of typing "/".
