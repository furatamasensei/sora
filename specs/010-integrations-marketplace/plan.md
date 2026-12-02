# Implementation Plan: Integrations Marketplace

**Branch**: `feat/integrations-app` | **Date**: 2026-12-02 | **Spec**: [spec.md](spec.md)
**Input**: Feature specification from `/specs/010-integrations-marketplace/spec.md` plus the owner's binding design
(one Google grant per account, tool ids and scopes, HTTP API, core tools, app screens).

## Summary

An "Integrasi" page lists the five Google tools (Calendar, Sheets, Docs, Drive, Gmail); installing one asks Google only
for that tool's scope and adds it to the account's single sealed grant on the Sorarin server. The server owns grants,
health, sync and every Google call; the Rust `core` offers the model only the tools that are installed (fetched from
`GET /integrations` at session start) and calls the server's `/integrations/*` endpoints; the Flutter app shows the
five tools, installs/uninstalls/reconnects, and offers a two-way agenda sync after Calendar is installed.

## Technical Context

**Language/Version**: Dart 3.14 / Flutter 3.50 (app), Rust 2021 edition (core; no cargo run in this worktree)
**Primary Dependencies**: Flutter app on the house package `material_ui` + `tabler_icons_plus`, `go_router`,
`flutter_bloc`, `dio`, `google_sign_in`, gen-l10n; Rust `core` on `serde_json` and its own `net` helpers.
**Storage**: Server: sealed per-account grant record + installed tool ids + Sora file index (owned by the sorarin
repo). App: no local storage of tools (server is the source of truth); the HTTP cache of `ApiClient` only.
**Testing**: `flutter test app/test/features/integrations`, agenda/drawer tests; `cargo test -p sora-core integrations`,
`cargo test -p sora-core tools` (the parent runs them).
**Target Platform**: Android phone (install possible), Linux/Windows/macOS desktop (same states, install explained),
glasses hidden for now.
**Project Type**: mobile + desktop app over a shared Rust core and a remote server.
**Performance Goals**: Integrasi list renders from one GET; install finishes in < 30 s including Google's screen;
calendar sync offer/result reported without blocking the app (server sync route allows 2 min).
**Constraints**: Devices never hold Google grants; every text localized in id/en/ja/pt-BR; every page works from
360 dp to 1920 dp; no new dependency.
**Scale/Scope**: 5 tools, 1 route (`/integrations` with a detail child), 9 core tools, 11 HTTP endpoints (server side).

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

- **I. Evidence Before Conclusions** — pass: verification rests on the tests listed in quickstart.md; no behavior claim
  without a test.
- **II. Smallest Complete Change** — pass: reuse `CalendarRepository`, `ApiClient`, `Readable`, `confirm()`,
  `DrawerTile`, the existing `/agenda/sync`; one new repository, one list page and one detail page.
- **III. The Owner's Privacy** — pass: grants stay sealed on the server (FR-020); devices see only
  `installed/health/account`; core sends the session token exactly as `kalender` already does.
- **IV. One Codebase, Three Devices** — pass: tool gating and every Google call live in `core` and the server, so the
  phone, computers and the glasses share one behavior; the app only displays state and starts installs.
- **V. Plain Indonesian for Users** — pass: all new texts come from ARB files with plain wording; server error strings
  never surface (`userError`).

No violations, no complexity to justify.

## Project Structure

### Documentation (this feature)

```text
specs/010-integrations-marketplace/
├── plan.md              # this file
├── research.md          # Phase 0: decisions (grant model, scopes, gating, draft confirm)
├── data-model.md        # Phase 1: entities and states
├── contracts/
│   ├── http.md          # the server API the app and core speak
│   └── core-tools.md    # the model-facing tools in core/src
├── quickstart.md        # Phase 1: how to prove it works
└── tasks.md             # Phase 2: tasks (server tasks marked done by the parallel worker)
```

### Source Code (repository root)

```text
core/src/
├── integrations.rs      # new: installed-tool gating, the 9 model tools, server calls, gmail draft confirm
├── tools.rs             # tool registry: integration tools added when installed
├── agent.rs             # installed list on the agent, fetched at session start, cleared on 409; prompt line
└── lib.rs               # module declaration

app/lib/
├── app/router.dart                     # one route: /integrations (+ :id child)
├── app/services.dart                   # wiring IntegrationsRepository
├── features/home/view/widgets/home_drawer.dart   # one entry: Integrasi
├── features/agenda/view/agenda_page.dart         # connect banner/button → quiet Integrasi link
├── features/integrations/data/integrations_repository.dart
├── features/integrations/view/integrations_page.dart
├── features/integrations/view/integration_detail_page.dart
├── features/integrations/view/widgets/tool_tile.dart
├── features/integrations/view/widgets/sync_offer_sheet.dart
├── features/calendar/data/calendar_repository.dart # keeps the agenda's status/sync path; install moves to integrations
└── l10n/app_{en,id,ja,pt}.arb                      # keys prefixed integrations

app/test/features/integrations/                     # repository + list + detail tests (360, 1280, 1.6 text)
app/test/features/agenda/agenda_page_test.dart      # banner asserts replaced by the quiet link
```

**Structure Decision**: the app follows its existing feature split (`data/`, `view/`, `view/widgets/`); the Rust
core keeps one module per capability (`calendar.rs`, `memos.rs`, …), so integrations becomes one module registered in
`tools.rs` and gated by an installed list held on the `Agent`. Server code lives in the sorarin repository and is
implemented in parallel; this plan records its contract only.

## Complexity Tracking

No constitution violations.
