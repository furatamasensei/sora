# Tasks: Library Documents

**Input**: [plan.md](plan.md), [spec.md](spec.md), [data-model.md](data-model.md),
[contracts/library-documents.md](contracts/library-documents.md)

Paths: `server/` is in the sorarin repo, `app/` in the sora repo.

## Phase 1: Setup

None: both repos and features exist.

## Phase 2: Foundational (server list, blocks every story)

- [x] T001 Add `sora_documents(sorarin, sub)` in server/src/actions/integrations.rs returning the grant's files with
  `origin == "sora"` and tool in sheets/docs/slides/forms as data-model.md `Document.id`, `Document.tool`,
  `Document.name`, `Document.url`, `Document.created`
- [x] T002 Add a pure `document_page(files, cursor, limit)` (newest first by `created`, ties by id, cursor
  `"<created>:<id>"`) and the `kind=document` branch in server/src/http/handlers/library.rs per
  contracts/library-documents.md, with a unit test for filtering, order and paging without repeats

## Phase 3: User Story 1 - See the files Sora made (P1)

**Independent test**: Sora creates a sheet and a doc; Library → Dokumen lists both, newest first.

- [x] T003 [US1] Add `LibraryDocument` (data-model.md `Document.*`), `documents()` paging, `documentSnapshot`,
  `documentChanges`, prefetch and forget in app/lib/features/library/data/library_repository.dart
- [x] T004 [P] [US1] Add `libraryTabDocuments`, `libraryDocumentsEmptyTitle`, `libraryDocumentsEmptyBody` to
  app/lib/l10n/app_id.arb and app/lib/l10n/app_en.arb, then regenerate l10n
- [x] T005 [US1] Add the third tab with a paged list (ToolIcon, name, day made), empty state and retry in
  app/lib/features/library/view/library_page.dart

## Phase 4: User Story 2 - Open a file from the list (P1)

**Independent test**: tap a sheet in Dokumen: the sheet viewer opens; tap a doc: the header with open-in-Google.

- [x] T006 [US2] On tap push the viewer route with `ViewerFile(tool, id, name, url)` in
  app/lib/features/library/view/library_page.dart (its own page on every window: the chat panel is not beside Library)

## Phase 5: User Story 3 - The list follows chat (P2)

- [x] T007 [US3] Refresh documents in `followSora` on `sheets_create`, `docs_create`, `slides_create`,
  `forms_create` tool events and on `changed: library` in app/lib/features/library/data/library_repository.dart

## Phase 6: Polish

- [x] T008 [P] Repository parse + tab widget tests in app/test/features/library/ (update existing tests for 3 tabs)
- [x] T009 Run quickstart.md checks: `cargo test -p sorarin-server --lib library`, `flutter test test/features/library/`

## Dependencies

T001 → T002 → (US1: T003 → T005; T004 parallel) → US2 (T006) → US3 (T007) → T008/T009.

## Parallel Examples

- T004 (l10n) alongside T003 (repository).
- T008 tests alongside T007.

## Implementation Strategy

MVP: Phase 2 + US1 + US2 (list and open). US3 follows in the same PR; it is a few lines.
