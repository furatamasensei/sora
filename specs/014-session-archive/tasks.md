# Tasks: Session archive and delete

## Phase 1: Setup

- [x] T001 Add session/archive strings to all four ARB files
- [x] T002 [P] Accept the optional `archived` field in server session validation

## Phase 2: User Story 1 - archive with undo (P1)

- [x] T003 [US1] Add `archived` to SessionSummary and summarize
- [x] T004 [US1] SessionsRepository: raw memory, setArchived read-modify-write
- [x] T005 [US1] Drawer: long-press / trailing menu action sheet, archive, undo snackbar
- [x] T006 [US1] Repository test: archived flag, filtering, PUT body

## Phase 3: User Story 2 - delete with confirmation (P2)

- [x] T007 [US2] SessionsRepository.delete (PUT null)
- [x] T008 [US2] Confirmation dialog with red destructive button; delete open talk -> new chat
- [x] T009 [US2] Red destructive option in the shared confirm helper

## Phase 4: User Story 3 - Archive page (P3)

- [x] T010 [US3] app/lib/features/chat/view/archive_page.dart
- [x] T011 [US3] /archive route and rows in the drawer list and Settings
- [x] T012 [US3] Archive page widget test

## Phase 5: Core

- [x] T013 [P] save() keeps archived with a read-modify-write
- [x] T014 [P] Tests: save keeps archived, sesi_lama reads archived, stale by activity only
