# Tasks: Library

**Input**: `/specs/036-library/` (spec, plan, design doc)

- [x] T001 Server: `attachments.source` column + index (`server/migrations/006_attachment_source.sql`)
- [x] T002 Server: `put_attachment(source)` and `library(sub, before, limit)` in `server/src/actions/records.rs`
- [x] T003 Server: `GET /library` handler and route
- [x] T004 Server: the picture tool stores with `source = "gambar"`
- [x] T005 App: `LibraryRepository` paging `GET /library`
- [x] T006 App: `LibraryPage` two-column grid, gap 8, radius 12, load more, empty and retry states
- [x] T007 App: `LibraryViewer` full screen, pinch to 4x, swipe, Save (`gal`), Share (`share_plus`)
- [x] T008 App: drawer row, `/library` route, repository in `Services`
- [x] T009 App: labels in the four languages + `gen-l10n`
- [x] T010 App: Android gallery permission for API 29 and older
- [x] T011 Test: repository pages and failures (`library_repository_test.dart`)
- [x] T012 Manual on the phone: grid, tap, pinch, swipe, save to gallery, share
- [x] T013 The chat's picture preview saves and shares through the same `core/image_actions.dart`, and no read-aloud button sits under a reply that draws a picture
