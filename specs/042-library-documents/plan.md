# Implementation Plan: Library Documents

**Branch**: `042-library-documents` | **Date**: 2026-12-12 | **Spec**: [spec.md](spec.md)

## Summary

Library gains a third tab, Dokumen, listing the Google files Sora created (Sheets, Docs, Slides, Forms), newest first
and paged. The server already remembers every file Sora touches in the account's Google grant (`FileRecord`: name,
url, tool, created_at, origin); `GET /library?kind=document` serves the `origin == "sora"` ones. The app adds a
`LibraryDocument` page reader to `LibraryRepository`, a list tab in `LibraryPage`, and opens a tapped file in the
existing `ViewerPage` route (sheet viewer for sheets, header with open-in-Google for the rest).

## Technical Context

**Language/Version**: Rust 2024 (sorarin server, laravel-rust), Dart 3 / Flutter (sora app)
**Primary Dependencies**: existing only: laravel-rust HTTP, flutter_bloc, go_router, material_ui, tabler_icons_plus
**Storage**: none new; reads the encrypted Google grant already stored per account
**Testing**: `cargo test -p sorarin-server --lib library` (pure page function), `flutter test test/features/library/`
**Target Platform**: Android, Windows/macOS desktop, web (one Flutter app)
**Project Type**: mobile + desktop app with an API server
**Performance Goals**: one grant read per page; first page shows the cached list at once (SC-003)
**Constraints**: no new store, no Google API call to list (the list must work while Google is unreachable)
**Scale/Scope**: tens to a few hundred files per account

## Constitution Check

- **I. Evidence Before Conclusions**: the list reads the record the server already writes on every create; checked
  in `integrations::record` (all creates pass `origin = "sora"`).
- **II. Smallest Complete Change**: one query branch on the server, one repository method, one tab, reuse of
  `ViewerPage`, `EmptyState`, `Paged`, `ToolIcon`. No new store or endpoint family.
- **III. The Owner's Privacy**: only the caller's own grant is read; the list carries name, link and date only.
- **IV. One Codebase, Every Device**: the list comes from the server; the tab is shared Flutter code for every device.
- **V. Plain Indonesian for Users**: tab "Dokumen", empty state in Indonesian (with English l10n).

Gate: PASS (pre- and post-design).

## Project Structure

```text
sorarin/server/src/http/handlers/library.rs      # kind=document branch + pure page function + unit test
sorarin/server/src/actions/integrations.rs       # sora_documents(): the grant's Sora-made files, newest first
sora/app/lib/features/library/data/library_repository.dart   # LibraryDocument + documents() + follow chat
sora/app/lib/features/library/view/library_page.dart         # third tab, list rows, open in ViewerPage
sora/app/lib/l10n/app_id.arb, app_en.arb                     # tab + empty-state strings
sora/app/test/features/library/                               # repository parse + tab widget test
```

**Structure Decision**: extend the existing Library feature on both sides; no new module.

## Complexity Tracking

None.
