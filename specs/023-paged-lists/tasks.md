# Tasks: Paged lists

**Input**: Design documents from `/specs/023-paged-lists/`

## Phase 1: Server (C:/Users/donny/dev/wt/sorarin-lists)

- [x] T001 `server/src/actions/paging.rs`: limit clamp, `key|id` cursor encode/decode, keyset `slice`, unit tests
- [x] T002 `server/src/actions/mod.rs`: `pub mod paging`
- [x] T003 `server/src/http/handlers/sessions.rs`: `GET /sessions/page` (summaries, archived filter, title rule)
- [x] T004 `server/src/http/handlers/sessions.rs`: `GET /sessions/{id}/page` (turns, newest first)
- [x] T005 `server/src/actions/automations.rs` + handler: `runs_page`, `runs_json_page`, `GET /automations/runs/page`
- [x] T006 `server/src/routes/mod.rs`: the three routes, before `/sessions/{id}/page`'s pattern
- [x] T007 `server/tests/paging_tests.rs`: order, cursor stability under an insert, archive filter, title, turns, 404,
  account isolation for runs

## Phase 2: App shared primitive (C:/Users/donny/dev/wt/sora-lists)

- [x] T008 `app/lib/core/paging.dart`: `Page`, `Paged` (seed, refresh, more, retry, dedupe), `PagedListView`
  (600 dp trigger, loader, retry)
- [x] T009 `app/lib/l10n/app_{en,id,ja,pt}.arb`: `listRetry`, `listMore`

## Phase 3: User story 1 — the drawer and the archive (P1)

- [x] T010 `sessions_repository.dart`: `page()`, `pageSnapshot()` (the last first page per side); drop the whole-map
  `list()`/`summarize()` the drawer no longer needs and the one-off `archivedSnapshot`
- [x] T011 `session_list.dart`: `Paged` over `/sessions/page`, group headers per row, leading page tiles, archive
  tile; archive/delete drop the row without a network round
- [x] T012 `home_drawer.dart`: its pages become the list's leading rows (one lazy scrollable)
- [x] T013 `archive_page.dart`: the paged archive, seeded from memory, pull-to-refresh

## Phase 4: User story 2 — chat history (P1)

- [x] T014 `chat_view.dart`: build the newest 40 turns, 40 more 600 dp before the top, the window resets per talk

## Phase 5: User story 3 — every other long list (P2)

- [x] T015 `notes_page.dart`: the masonry becomes a lazy row grid (a row of cards at a time)
- [x] T016 `finance_page.dart`: records build row by row (day headers precomputed, receipts on top)
- [x] T017 `todo_lists_page.dart`: `ReorderableListView.builder` on a phone, lazy card rows on a wide window
- [x] T018 `todo_list_card.dart`: a done list builds 40 rows and shows the rest on request

## Phase 6: Tests

- [x] T019 `server/tests/paging_tests.rs` (see T007)
- [x] T020 `app/test/core/paging_test.dart`: one page in flight, no duplicates, retry, seed + refresh, add/drop,
  widget: load-more 600 dp before the end, retry footer
- [x] T021 `app/test/features/chat/sessions_paging_test.dart`: page parsing, cursor/archived query, offline
- [x] T022 update `archive_page_test.dart`, `home_layout_test.dart`, `shell_panel_test.dart` to the paged repository

## Phase 7: Verification (the root agent runs these)

- [ ] T023 `cd server && cargo test --test paging_tests`
- [ ] T024 `cd app && flutter pub get && flutter gen-l10n && flutter analyze lib test`
- [ ] T025 `flutter test test/core/paging_test.dart test/features/chat/sessions_paging_test.dart
  test/features/chat/archive_page_test.dart test/features/chat/chat_view_test.dart
  test/features/notes/notes_page_test.dart test/features/finance/finance_page_test.dart
  test/features/home/home_layout_test.dart test/features/home/shell_panel_test.dart
  test/features/todo/todo_responsive_test.dart test/features/todo/todo_master_detail_test.dart`
