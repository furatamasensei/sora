# Implementation Plan: Paged lists

**Branch**: `feat/lists` | **Date**: 2026-12-04 | **Spec**: `specs/023-paged-lists/spec.md`

**Input**: Feature specification from `/specs/023-paged-lists/spec.md`

## Summary

Two new server routes answer a growing list a page at a time (`/sessions/page` for the drawer and the archive,
`/sessions/{id}/page` for one talk's turns, `/automations/runs/page` for the run inbox) with keyset cursors, while
the whole-map routes stay untouched for the Rust core and older apps. In the app, one shared paging primitive
(`Paged<T>` + `PagedListView<T>`) reads the next page 600 dp before the end, dedupes, retries, and never overlaps;
the drawer and the archive use it over the server pages, chat history reveals its turns a page at a time, and the
freely-scrollable local lists (finance records, notes, done to-dos, the lists overview) become lazy.

## Technical Context

**Language/Version**: Rust (server, edition 2024), Dart/Flutter 3.x (app)

**Primary Dependencies**: `laravel-rust` 0.1.4 (server), `material_ui`, `flutter_bloc`, `dio` (app)

**Storage**: Postgres JSON documents sealed per account (`records::blob`), plus `automation_runs` rows

**Testing**: `cargo test --test paging_tests` (server), `flutter test test/core/paging_test.dart` and the
sessions/archive tests (app)

**Target Platform**: Android phone, Windows desktop

**Project Type**: mobile/desktop app + server

**Performance Goals**: page 1 of the drawer in one small request (`/sessions/page` returns ≤30 summaries, no
turns); a 500-row list builds only visible rows

**Constraints**: the whole-map responses must not change; no new dependencies; offline keeps what is shown

**Scale/Scope**: 50 talks per account (server keeps the newest 50), up to hundreds of turns each, unlimited runs

## Constitution Check

No project constitution file (`.specify/memory/constitution.md`) exists; the repository rules in `AGENTS.md`
apply: no new dependency, dumb-and-short code, tests next to existing ones, conventional commits.

## Project Structure

### Documentation (this feature)

```text
specs/023-paged-lists/
├── spec.md
├── plan.md
├── research.md
├── contracts/
│   └── paged-lists.md
└── tasks.md
```

### Source Code (repository root)

```text
# server (C:/Users/donny/dev/wt/sorarin-lists)
server/src/actions/paging.rs            # limit clamp, cursor encode/decode, keyset slice
server/src/actions/mod.rs               # pub mod paging
server/src/actions/automations.rs       # runs_page / runs_json_page (keyset on at, id)
server/src/http/handlers/sessions.rs    # GET /sessions/page, GET /sessions/{id}/page
server/src/http/handlers/automations.rs # GET /automations/runs/page
server/src/routes/mod.rs                # the three routes
server/tests/paging_tests.rs            # order, cursor stability, archive filter, account isolation

# app (C:/Users/donny/dev/wt/sora-lists)
app/lib/core/paging.dart                # Page, Paged, PagedListView
app/lib/features/chat/data/sessions_repository.dart   # page(), pageSnapshot()
app/lib/features/chat/view/session_list.dart          # the drawer: leading tiles + paged talks
app/lib/features/chat/view/archive_page.dart          # paged archive
app/lib/features/chat/view/chat_view.dart             # the newest 40 turns, 40 more on scroll-up
app/lib/features/home/view/widgets/home_drawer.dart   # its pages become the list's leading rows
app/lib/features/notes/view/notes_page.dart           # lazy row grid
app/lib/features/finance/view/finance_page.dart       # lazy record rows
app/lib/features/todo/view/todo_lists_page.dart       # lazy lists overview
app/lib/features/todo/view/widgets/todo_list_card.dart# a done list shows a page of rows
app/lib/l10n/app_{en,id,ja,pt}.arb      # listRetry, listMore
app/test/core/paging_test.dart
app/test/features/chat/sessions_paging_test.dart
```

## Phase 0: Research

`research.md`.

## Phase 1: Design

- Data model: no new tables. Cursors are positions in an existing ordering; `automation_runs` pages by `(at, id)`.
- Contract: `contracts/paged-lists.md`.

## Phase 2: Tasks

`tasks.md`.
