# Implementation Plan: Session archive and delete

**Branch**: `feat/devtools-archive` | **Date**: 2026-12-03 | **Spec**:
specs/014-session-archive/spec.md

## Summary

Add the `archived` flag to stored sessions. The app reads it into summaries, filters the drawer, and adds an
action sheet/trailing menu plus an Archive page. Core's `save()` copies an existing flag onto the rewritten
object, and the server accepts the optional field.

## Technical Context

**Language/Version**: Dart 3.14 / Flutter; Rust (core + Sorarin server)

**Primary Dependencies**: flutter_bloc, go_router, material_ui, serde_json, laravel-rust

**Storage**: server `/sessions` (sealed per account); no new endpoint

**Testing**: flutter_test repository tests; `cargo test -p sora-core --lib sessions::`;
`cargo test -p sorarin-server --lib actions::accounts::tests::sessions_are_validated`

**Target Platform**: Android phone, desktop, server

**Constraints**: no paid calls; server field optional; no new dependency

## Constitution Check

- Evidence before conclusions: core and server changes carry unit tests.
- Smallest complete change: one optional field, no new route endpoint.
- One codebase, three devices: the flag is in the shared server object; core preserves it.

## Project Structure

```text
app/lib/features/chat/data/sessions_repository.dart     # archived field, setArchived, delete
app/lib/features/chat/view/session_list.dart            # long-press/menu, undo, archive row
app/lib/features/chat/view/archive_page.dart            # /archive
app/lib/features/home/view/widgets/home_drawer.dart     # DrawerTile onLongPress/trailing
app/lib/features/settings/view/settings_page.dart       # Archive row
app/lib/app/router.dart                                 # /archive route
app/lib/l10n/app_{en,id,ja,pt}.arb
app/test/features/chat/sessions_repository_test.dart
app/test/features/chat/archive_page_test.dart
core/src/sessions.rs                                    # save keeps archived, tests
server/src/actions/accounts.rs                          # session_ok accepts archived
```

**Structure Decision**: the feature stays in the existing chat feature; the Archive page is a sibling of the
drawer list and uses the same repository and ChatCubit.

## Complexity Tracking

No violations.
