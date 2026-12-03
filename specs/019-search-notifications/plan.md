# Implementation Plan: Search and Notifications

**Branch**: `feat/search-notifications` (Sora worktree)
**Spec**: [spec.md](./spec.md) · **Data**: [data-model.md](./data-model.md) · **Quickstart**: [quickstart.md](./quickstart.md)

## Summary

Two new app-only features, both fed by the repositories' memory snapshots and both opened from the drawer's logo row.
`features/search` holds the pure matcher and the search page; `features/reminders` holds the pure reminders builder,
the read store, the page, the bell, and the to-do notification scheduler.

## Technical Context

- Flutter app only; no server, no Rust, no new dependency.
- Existing plugin for phone notifications: `flutter_local_notifications` + `timezone` (already used by
  `features/finance/data/debt_reminders.dart`).
- Existing stores: `AgendaRepository`, `TodoRepository`, `NotesRepository`, `FinanceRepository`,
  `SessionsRepository` (each already prefetched at sign-in).
- `context.l10n` for every string; four catalogues.

## Constitution Check

- Evidence: the matcher, the reminders builder and the to-do notification plan are pure functions with unit tests;
  the two pages and the bell have widget tests.
- Smallest complete change: no new dependency, no new route parameter type, no change to the stores' shapes (only an
  optional `searchText` on `SessionSummary` and an optional initial day on `AgendaCubit`).
- Privacy: nothing leaves the device; search and reminders are computed locally.
- One codebase: the app owns both features; no duplicated server logic.
- Plain language: every string in the four catalogues.

## Project Structure (touched)

```text
app/lib/
  features/search/data/search_index.dart          fold/matchRanges/searchAll (pure)
  features/search/view/search_page.dart
  features/search/view/widgets/highlighted.dart
  features/search/view/item_links.dart            opens an item from search or reminders
  features/reminders/data/reminder.dart           buildReminders (pure), buckets
  features/reminders/data/reminder_store.dart     seen ids in SharedPreferences
  features/reminders/data/todo_reminders.dart     planTodoReminders (pure) + schedule (Android)
  features/reminders/view/notifications_page.dart
  features/reminders/view/widgets/reminders_badge.dart
  app/router.dart                                 /search, /notifications, agenda day
  features/home/view/widgets/home_drawer.dart     the two buttons; openPage carries extras
  features/agenda/{bloc,view}                     optional initial day
  features/todo/view/{todo_list_page,widgets/todo_list_card}.dart   optional task to open
  features/todo/data/todo_repository.dart         sync to-do notifications on load/save
  features/chat/data/sessions_repository.dart     untruncated text for the match
  lib/l10n/app_{en,id,ja,pt}.arb                  new keys
app/test/features/
  search/{search_index_test,search_page_test}.dart
  reminders/{reminder_test,reminder_store_test,todo_reminders_test,notifications_page_test}.dart
  home/{home_layout_test,shell_panel_test}.dart   drawer buttons and badge
```

## Risks

- The conversations' group needs one request; a very slow network delays only that last group.
- The badge is not live while the drawer stays open; it is rebuilt on the next open, on Sora's changes, and on a page
  change.
- A to-do notification repeats the task text on the lock screen; a shared phone shows it. The channel can be silenced
  in Android's settings, like the debts'.
