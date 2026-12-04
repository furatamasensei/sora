# Tasks: Search and Notifications

Legend: [A] Sora worktree (`C:/Users/donny/dev/wt/sora-search-notifications`). App only, no server. No task runs a
build or a test (the root agent does, once, at the PR).

## Phase 1 — Pure data

- [x] T001 `search/data/search_index.dart`: `fold`, `matchRanges`, `SearchHit`, `SearchGroup`, `searchAll` over
      conversations, agenda, to-dos (with subtasks), notes (folders out) and money (receipt lines too).
- [x] T002 `reminders/data/reminder.dart`: `Reminder`, buckets, `buildReminders` (24 h agenda, today/late
      to-dos, 3-day/late debts), stable ids.
- [x] T003 `reminders/data/todo_reminders.dart`: `planTodoReminders` + Android scheduling on the existing plugin.
- [x] T004 `reminders/data/reminder_store.dart`: seen ids in SharedPreferences, pruned on each read.

## Phase 2 — Wiring

- [x] T005 `home_drawer.dart`: search and bell buttons in the logo row; `openPage` carries extras and completes
      when the page is left.
- [x] T006 `router.dart`: `/search`, `/notifications`, and `/agenda` taking a day.
- [x] T007 `AgendaPage`/`AgendaCubit`: optional initial day.
- [x] T008 `TodoListPageArgs.task` + `TodoListCard.initialTask`: a list page opens with a task open.
- [x] T009 `sessions_repository.dart`: untruncated title + first line for the match.
- [x] T010 `todo_repository.dart`: resync the to-do notifications after a load and after a save.

## Phase 3 — Pages

- [x] T011 `search/view/search_page.dart` + `widgets/highlighted.dart`: field in the app bar, grouped results,
      five rows then "See all", idle and no-results states.
- [x] T012 `search/view/item_links.dart`: open conversation, agenda day, task in its list, note, Keuangan.
- [x] T013 `reminders/view/notifications_page.dart`: three groups, rows with when and where, marks read on open.
- [x] T014 `reminders/view/widgets/reminders_badge.dart`: unread count in the drawer's bell.

## Phase 4 — Strings and tests

- [x] T015 23 keys in `app_{en,id,ja,pt}.arb`.
- [x] T016 Unit tests: matcher (case, accents, groups, subtasks, folders, receipt lines), reminders builder (windows,
      all-day, late, done, settled, ids, order), to-do plan (time, 08:00, passed, done, past, ids), read store.
- [x] T017 Widget tests: search page (groups, see all, accents, no results, idle), notifications page (groups, mark
      read, empty), drawer (both buttons, badge count).
- [x] T018 Existing home tests carry the three extra repositories the badge reads.

## Phase 5 — Verify (root agent only)

- [ ] T019 `flutter gen-l10n`; `flutter analyze` on the touched files.
- [ ] T020 `flutter test test/features/search test/features/reminders test/features/home test/features/todo`.
