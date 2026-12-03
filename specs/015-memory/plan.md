# Implementation Plan: Memory

**Branch**: `feat/memory-instructions` | **Date**: 2026-12-03 | **Spec**: `specs/015-memory/spec.md`

## Summary

A per-account fact store on the Sorarin server (`/memories`), a core tool `ingat` (add/update/forget), facts plus
the account's switch and custom instructions read together from `/prefs` each turn and injected into the cached system
prompt, and an app page with the switch and the fact list. Nothing per-device: the phone, desktop and glasses all run
`sora-core` and talk to the same account.

## Technical Context

- **Language/Version**: Rust 2024 (`core`, `server`), Dart 3.14 / Flutter 3.50 (`app`).
- **Primary dependencies**: `serde_json` (wire), `laravel-rust` (server store), `flutter_bloc` (app state).
- **Storage**: Postgres table `memories` (one sealed JSON blob per account), same `records::blob`/`set_blob` path as
  `memos`; the switch and instructions share the existing `settings` blob.
- **Testing**: `cargo test -p sora-core --lib memory::`, `cargo test -p sorarin-server --lib actions::accounts::`,
  `cargo test -p sorarin-server --test storage_tests`, Flutter tests under `app/test/features/memory`.
- **Constraints**: no new dependency; no secret may leave unsealed; the four app languages; no loading spinner.

## Constitution Check

- I. Evidence: the feature is covered by unit tests for prompt assembly, the tool, the server store and the pages.
  No performance claim is made.
- II. Smallest change: reuses the sealed-document pattern, the `finance::call` helper, the repository/prefetch/cubit
  pattern, the settings `_Group`, `Readable`, and the existing SettingsSync storage. No new abstraction.
- III. Privacy: the store is sealed per account; secrets and placeholders are refused; facts never carry an email.
- IV. One codebase: all three devices get the facts from the same `core` prompt, and `/prefs` accepts device tokens.
- V. Plain Indonesian: tool guidance and app strings in the owner's words, four locales.

No violations.

## Project Structure

### Documentation

- `specs/015-memory/spec.md`, `plan.md`, `research.md`, `data-model.md`, `contracts/api.md`, `quickstart.md`, `tasks.md`.

### Source

- `core/src/memory.rs` — `Fact`, `Context`, `spec()`, `context()`, `prompt_list()`, `run()`, tests.
- `core/src/tools.rs` — offer `ingat` when signed in, dispatch `run_with`.
- `core/src/agent.rs` — read `context()` each turn, inject instructions/facts, gate the tool with the switch, tests.
- `server/migrations/001_init.sql` — `memories` table.
- `server/src/models/memory.rs`, `records.rs`, `actions/accounts.rs` (`memory_ok`), handlers `memories.rs` and
  `prefs.rs`, `routes/mod.rs`; tests in `server/tests/storage_tests.rs`.
- `app/lib/features/memory/{data,bloc,view}` — repository, memory cubit, instructions cubit, pages.
- `app/lib/features/settings/view/widgets/memory_switch_tile.dart` and the Settings rows.
- `app/lib/app/{services,app,app_cubit,router}.dart` — wiring, prefetch, routes.

## Phase 0 — Research

See `research.md`.

## Phase 1 — Design

See `data-model.md` and `contracts/api.md`.

## Phase 2 — Implementation

See `tasks.md`.

## Notes

The instructions and the switch ride the existing `/settings` document; only `/prefs` is new as a read view, because
`/settings` rejects a device token (glasses). `/memories` is a new sealed blob because facts must be readable and
writable by every device and must not share the notes' merge semantics.