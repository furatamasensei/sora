# Implementation Plan: Custom Instructions

**Branch**: `feat/memory-instructions` | **Date**: 2026-12-03 | **Spec**: `specs/016-custom-instructions/spec.md`

## Summary

Two free-text fields per account, stored in the existing sealed `/settings` document (`about`, `style`), read by
`sora-core` together with the memory switch and facts through `GET /prefs`, and appended to the cached system prompt.
The app edits them on their own page with a 1500-character counter and a short debounce; the same repository and
prefetch already added for memory carry the values, so no new server storage or migration is needed.

## Technical Context

- **Language/Version**: Rust 2024 (`core`), Dart 3.14 / Flutter 3.50 (`app`).
- **Storage**: the existing `settings` table/document on Sorarin; no migration.
- **Wire**: `GET /prefs` (added by `015-memory`); writes through the existing `PUT /settings` merge.
- **Testing**: core prompt tests (`memory::`, `agent::`), server `/prefs` test (`storage_tests`), Flutter
  `test/features/memory/instructions_*`.
- **Constraints**: four app languages; no new dependency; no loading spinner; instructions only when signed in.

## Constitution Check

- I. Evidence: prompt inclusion/omission and the save path are unit/widget tested; no performance claim.
- II. Smallest change: reuses `SettingsSync`'s store, the existing `/settings` merge and the memory prefetch; no new
  table, endpoint family, or state framework.
- III. Privacy: the text is sealed on the server like the rest of settings; it never goes to a third party except as part
  of the prompt, as the owner asked.
- IV. One codebase: the prompt change lives in `sora-core`, so phone, desktop and glasses all get it; `/prefs` serves
  device tokens.
- V. Plain Indonesian: labels and hints in the owner's words in four locales.

No violations.

## Structure

- `core/src/agent.rs` — include `about`/`style` in `system_prompt`; prompt tests.
- `app/lib/features/memory/data/memory_repository.dart` — read `/prefs`, write `/settings`.
- `app/lib/features/memory/bloc/instructions_cubit.dart` and `view/instructions_page.dart`.
- `app/lib/features/settings/view/settings_page.dart` — the row that opens the page.
- `app/lib/app/router.dart` — `/instructions`.

## Phases

- Phase 0: `research.md`.
- Phase 1: `data-model.md`, `contracts/api.md`.
- Phase 2: `tasks.md`.