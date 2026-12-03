# Implementation Plan: Integration States, Plans and Results in Chat

**Branch**: `012-integration-chat-states` (sora) + a branch of the same name in sorarin | **Date**: 2026-12-03 | **Spec**: [spec.md](spec.md)

## Summary

Integration work becomes visible and consent-gated. Core (shared by phone and desktop) emits real phase codes per integration step, replaces direct write-tool calls with one `rencana` tool whose calls run only on the owner's answer (plan id, consumed once), and appends ```plan / ```file blocks to the stored reply. The server moves Sheets to the `spreadsheets` scope and adds open-by-link, grid read, batch ops and single-cell write. The app renders plan and file cards in the chat and opens files in a new viewer panel (right side ≥ 1024 dp, own page below) with a spreadsheet grid.

## Technical Context

**Language/Version**: Rust 2024 (core, host, hub, sorarin server); Dart / Flutter 3.50.1 (app)
**Primary Dependencies**: existing (rinf 8.11, ureq in core, laravel-rs server, flutter_bloc, go_router, dio); new: `two_dimensional_scrollables` (R7)
**Storage**: conversations as text turns (existing); known files inside the sealed Google grant (existing `files` map)
**Testing**: `cargo test` (core lib modules, sorarin `integrations_tests`), `flutter test` (widget tests)
**Target Platform**: Android phone (arm64), Windows/macOS/Linux desktop app, sorarin server (Linux)
**Project Type**: mobile + desktop app with shared Rust core, plus web service
**Performance Goals**: phase visible ≤ 1 s after a step starts (SC-001); panel shows the tab ≤ 5 s after the reply (SC-004)
**Constraints**: 8 GB laptop (arm64-only phone builds, cargo -j2); no openssl in the Android graph; no secret in the app; plain Indonesian text
**Scale/Scope**: one owner per account; up to 1000 rows read per grid call

## Constitution Check

- I Evidence: R1 (embedded sign-in) rests on Google's published policy, not an on-device repro, and says so; R2 scope classes come from Google's scope pages (checked 2026-12-03). PASS.
- II Smallest change: reuses `activity` Status codes, reply fences (`reply_text.dart`), `ToolIcon`/`InfoChip`, the grant `files` map; one new dependency (R7, justified). The `rencana` gate replaces the Gmail draft gate rather than sitting beside it. PASS.
- III Privacy: `spreadsheets` widens Sora's reach to every spreadsheet: an owner decision (spec); every change still needs the owner's confirmation; tokens stay on the server. BENT, justified in Complexity Tracking.
- IV One codebase: gate, phases and blocks live in `core`; both hubs get the same two rules (forward `activity.*` Status, `PlanAnswer`). PASS.
- V Plain Indonesian: all new strings in the 4 ARBs; server codes mapped through `server_errors.dart`. PASS.

## Project Structure

### Documentation

```text
specs/012-integration-chat-states/
├── plan.md  research.md  data-model.md  quickstart.md
├── contracts/server-sheets.md  contracts/core-and-app.md
└── tasks.md (next step)
```

### Source Code

```text
core/src/agent.rs                              # rencana gate, plan state, phases, PlanAnswer, voice words, blocks
core/src/integrations.rs                       # sheets_open/tabs/read/batch, write-tool registry, server calls
host/src/hub.rs, host/src/assistant.rs         # desktop: forward activity.* Status, PlanAnswer job
app/native/hub/src/signals/mod.rs              # UiCommand::PlanAnswer
app/native/hub/src/actors/phone/{host,mod}.rs  # phone: forward activity.* Status, PlanAnswer
app/lib/l10n/native_text.dart + 4 ARBs         # phase texts
app/lib/features/chat/view/reply_text.dart     # ```plan / ```file fences
app/lib/features/chat/view/widgets/plan_card.dart, file_card.dart (new)
app/lib/features/viewer/ (new)                 # viewer panel host, sheet grid, cell edit
app/lib/features/chat/view/ (chat page)        # side by side on expanded windows
sorarin: server/src/actions/integrations.rs, services/google.rs, http/handlers/integrations.rs, routes/mod.rs
sorarin: server/tests/integrations_tests.rs
```

**Structure Decision**: existing layout; one new app feature folder `features/viewer` (the panel later hosts browser, PDF and document viewers).

## Phases

0. Research: done ([research.md](research.md)).
1. Design: [data-model.md](data-model.md), [contracts/](contracts/), [quickstart.md](quickstart.md).
2. Tasks: `/speckit-tasks`, ordered server → core → hubs → app, each story testable alone (US1 phases first).

## Complexity Tracking

| Bend | Why | Simpler alternative rejected |
|------|-----|------------------------------|
| Sensitive `spreadsheets` scope (III) | Owner wants Sora to edit existing spreadsheets | `drive.file` + Picker (owner declined); restricted Drive scope (yearly CASA) |
| New package `two_dimensional_scrollables` (II) | 2-D lazy grid with pinned headers | `DataTable` builds every cell and cannot pin |
