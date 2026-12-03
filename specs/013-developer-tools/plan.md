# Implementation Plan: Developer tools switch

**Branch**: `feat/devtools-archive` | **Date**: 2026-12-03 | **Spec**: specs/013-developer-tools/spec.md

## Summary

Make Settings stateful, read a device-local `developer_tools` boolean from SharedPreferences, and render the
technical rows only when it is on. The switch sits at the bottom; the developer groups follow it.

## Technical Context

**Language/Version**: Dart 3.14 / Flutter

**Primary Dependencies**: flutter, flutter_bloc, shared_preferences, material_ui

**Storage**: SharedPreferences (device-local)

**Testing**: flutter_test widget test in app/test/features/settings/settings_page_test.dart

**Target Platform**: Android phone, desktop

**Project Type**: mobile/desktop app

**Constraints**: no restart, no layout shift for user rows; no new dependency

## Constitution Check

- Evidence before conclusions: the widget test drives the toggle and asserts both states.
- Smallest complete change: one existing page, one existing preference package.
- Plain Indonesian: new strings go in all four ARB files.

## Project Structure

```text
app/lib/features/settings/view/settings_page.dart   # switch + conditional groups
app/lib/l10n/app_{en,id,ja,pt}.arb                  # switch labels
app/test/features/settings/settings_page_test.dart  # default off / on after toggle
```

**Structure Decision**: the page owns the preference; no cubit or repository is added because nothing else reads
it.

## Complexity Tracking

No violations.
