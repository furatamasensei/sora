# Feature Specification: Search and Notifications

**Feature Branch**: `feat/search-notifications` (Sora worktree)
**Created**: 2026-12-04
**Status**: Implemented
**Input**: The drawer's header (Sora's live orb and name) gets two buttons: search and notifications. Search is one
field over everything the app already holds in memory (conversations, agenda, to-dos, notes, money), grouped by kind,
with the matched part highlighted, and a tap opens the item. Notifications is a page of what needs attention (late,
today, later) built from the same stores, with an unread count on the bell and a phone notification when a to-do or a
debt comes due.

## Clarifications

### Session 2026-12-04 (owner asleep: every answer below is a recorded assumption)

- Q: Where do search and notifications live? → A: two icons at the right of the drawer's logo row, opening `/search`
  and `/notifications` through the drawer's own page opener (a panel page on a wide window, a pushed page on a phone).
- Q: Does search wait for the network? → A: no. Every store is read from its memory snapshot: the first frame has
  results. The conversations' group needs `SessionsRepository.list()` once; it is shown last, so its arrival moves
  nothing above it.
- Q: What does a conversation match on? → A: its title and its first user line (both already in the summary; the title
  is Sora's title or that first line, untruncated for the match).
- Q: What opens for a to-do result? → A: the list's page, with the task open (the same task page the list card opens,
  with its real actions): the task page needs the list's cubit and its pickers, so it is reached through the list.
- Q: What opens for a reminder? → A: the same as its search result: the agenda day, the task in its list, or Keuangan.
- Q: Do reminders need a server? → A: no. Agenda events starting within 24 h, to-dos due today or late (not done), and
  debts due within 3 days or late (not settled) are computed from the snapshots by a pure function.
- Q: What is "read"? → A: opening the notifications page marks every id it shows read, kept in SharedPreferences; ids
  that leave the list are forgotten. The bell shows how many it has not seen.
- Q: When does the badge refresh? → A: when the drawer opens, when Sora changes something (the agenda repository's
  change stream fires for to-do changes too), and when the open page changes.
- Q: Which phone notifications are scheduled? → A: to-do tasks, on the existing `flutter_local_notifications` plugin
  (a new "todo" channel): at the task's time, or 08:00 on its day when it has none, a minute from now if that time
  already passed today. Debts already had exactly this (`DebtReminders`, spec 006) and are reused, not duplicated;
  agenda events keep their existing reminders.
- Q: Are reminders live while the page is open? → A: no, the page reads the snapshots when it opens (as every other
  page here does); a change made after opening shows on the next open.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Find anything from the drawer (Priority: P1)

The owner opens the menu, taps the magnifier, types "rapat", and sees the agenda event, the task, the note, the
receipt and the conversation that mention it, each group with its count, the word "rapat" in bold. Tapping the task
opens its list with the task open.

**Why this priority**: without search the rest of the feature has no entry point.

**Independent Test**: with the stores prefetched, typing a word that exists in two stores shows both groups at once,
with no loading spinner and no network request.

**Acceptance Scenarios**:

1. **Given** the app's data is in memory, **When** the owner types a word, **Then** every matching group shows within
   the same frame, and the part that matched is highlighted.
2. **Given** a group with more than five results, **When** it is shown, **Then** five rows and "See all (n)" show; the
   button shows the rest and becomes "Show less".
3. **Given** the field is empty, **When** the page opens, **Then** it explains what is searched instead of showing
   everything.
4. **Given** "cafe" is typed and a note says "Café", **Then** the note is a result.

---

### User Story 2 - See what needs attention (Priority: P1)

The owner taps the bell: late items first, then today's, then what is coming; each row says what it is, where it sits
and when. The badge counted what was unread before; opening the page clears it.

**Why this priority**: the bell is the only way the owner learns what the phone already knows.

**Independent Test**: a task due yesterday and a debt due in two days show under "Terlambat" and "Akan datang", with
the bell counting 2 before the page is opened and 0 afterwards.

**Acceptance Scenarios**:

1. **Given** an event starting in the next day, a task due today and a debt due in three days, **When** the page opens,
   **Then** all three are listed in their groups and the bell had counted 3.
2. **Given** an event that started yesterday and is still going, **Then** it is listed as late.
3. **Given** an all-day task due today, **Then** it is under "Hari ini", not "Terlambat".
4. **Given** nothing due, **Then** the page says it is all clear and the bell shows no count.
5. **Given** the page was opened, **When** the drawer opens again, **Then** the bell shows no count.

---

### User Story 3 - A task due makes the phone ring (Priority: P2)

A to-do with a due date and time notifies at that time; an all-day task at 08:00 on its day. Checking it off or
deleting it takes the notification away; changing the date moves it.

**Why this priority**: the page is only seen when the owner looks; the notification finds them.

**Independent Test**: add a task due a minute from now, wait, and read the phone's notification.

**Acceptance Scenarios**:

1. **Given** a task due at 16:00 today, **When** the phone is idle at 16:00, **Then** one notification shows its text
   and its due date.
2. **Given** the same task is checked off, **Then** its notification is cancelled.
3. **Given** a task due in the past (yesterday), **Then** nothing is scheduled for it.
4. **Given** a task due today whose time already passed, **Then** its notification is a minute from now.

## Requirements *(mandatory)*

- **FR-001**: The drawer's header MUST offer search and notifications, the bell carrying an unread count hidden at 0.
- **FR-002**: Search MUST match conversations (title and first line), agenda events (title, place, description),
  to-dos and their subtasks (text, description, tags), notes (title and body, folders excluded), transactions (merchant,
  note, category, receipt lines) and debts (who, note), without case or accents.
- **FR-003**: Results MUST be grouped by kind with a count, at most five rows each until "See all", the matched part
  highlighted.
- **FR-004**: A result MUST open its item: the conversation (and back home), that agenda day, the task in its list, the
  note's editor, or Keuangan.
- **FR-005**: The notifications page MUST list agenda events starting within 24 h, to-dos due today or late and not
  done, and debts due within 3 days or late and not settled, grouped as late, today, upcoming.
- **FR-006**: Opening the notifications page MUST mark what it shows as read; the count MUST survive a restart and
  forget items that disappeared.
- **FR-007**: To-do due dates MUST schedule a local phone notification (at the time, or 08:00 when all-day), replaced
  when the lists change and cancelled when the task is done or gone.
- **FR-008**: Every new user-facing string MUST exist in all four catalogues (en, id, ja, pt).

## Success Criteria *(mandatory)*

- **SC-001**: Typing in search shows results on the next frame with no spinner and no request of its own.
- **SC-002**: The bell's count equals the reminders not yet seen, and is 0 right after the page has been opened.
- **SC-003**: Adding, checking off or rescheduling a task leaves exactly the expected phone notifications pending.

## Assumptions

- The screen's language is the app's; phone notifications use the device's language.
- Notifications are Android only, like the debts and agenda reminders already are.
- A reminder's "read" state is per device, not synced to the account.
