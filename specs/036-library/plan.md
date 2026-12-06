# Implementation Plan: Library

**Branch**: `feat/library` | **Date**: 2026-12-06 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `/specs/036-library/spec.md`; design in
`docs/superpowers/specs/2026-12-06-library-design.md`.

## Summary

A drawer page listing the pictures Sora drew for the account as a two-column grid, opened whole with pinch and swipe,
saved to the gallery or shared. The server marks drawn pictures (`attachments.source = 'gambar'`) and lists them a
page at a time on `GET /library`; the app draws the grid, reads bytes through the existing account-file path, and
uses `gal` and `share_plus` for Save and Share.

## Technical Context

**Language/Version**: Dart/Flutter (app), Rust (server).

**Primary Dependencies**: `Paged` + `PagedListView` patterns (`core/paging.dart`), `NotesRepository.image`
(account file bytes, cached per run), `go_router`, `flutter_bloc`; new: `gal` 3.0.1 (gallery save),
`share_plus` 13.3.1 (share sheet), `path_provider` (already present, for the share temp file).

**Storage**: none new. Pictures are the attachments already in R2/`attachments`; `GET /library` reads
`attachments` rows with `source = 'gambar'`.

**Testing**: `flutter test test/features/library/library_repository_test.dart`; `cargo test --test storage_tests`
plus a `library` handler check.

**Target Platform**: Android (primary), desktop and web (page works; Save reports failure where there is no gallery).

**Performance Goals**: first page in under 2 s; thumbnails decoded at 700 px, not full size.

**Constraints**: account-only reads; no captions or filenames per the owner; a native rebuild is needed for the two
new plugins.

**Scale/Scope**: one page, one repository, one endpoint, one migration; no other screen changes.

## Constitution Check

- **I. Evidence Before Conclusions**: paging behaviour and route are read from the codebase; the widget test runs
  the repository against a scripted server.
- **II. Smallest Complete Change**: reuses `Paged`, `NotesRepository.image`, the attachments path and the drawer's
  `DrawerTile`; one new repository, one page, one viewer, three small edits (services, router, drawer).
- **III. The Owner's Privacy**: pictures stay sealed in R2 and are read only through the account's token.
- **IV. The API Is a Contract**: `PUT/GET /attachments` unchanged; only `attachments.source` (nullable) and a new
  `GET /library` are added. The app degrades to an empty grid against an older server.
- **V. Plain Indonesian for Users**: empty, failure and permission lines are Indonesian in `app_id.arb`.

No violation.

## Project Structure

```text
sorarin/
  server/migrations/006_attachment_source.sql
  server/src/models/attachment.rs            # source
  server/src/actions/records.rs              # put_attachment(source), library()
  server/src/http/handlers/library.rs        # GET /library
  server/src/routes/mod.rs                   # route
  server/src/services/tools/gambar.rs        # source = "gambar"
sora/
  app/lib/features/library/data/library_repository.dart
  app/lib/features/library/view/library_page.dart
  app/lib/features/library/view/library_viewer.dart
  app/lib/app/services.dart                  # LibraryRepository
  app/lib/app/router.dart                    # /library
  app/lib/features/home/view/widgets/home_drawer.dart
  app/lib/l10n/app_{en,id,ja,pt}.arb
  app/android/app/src/main/AndroidManifest.xml
  app/test/features/library/library_repository_test.dart
```
