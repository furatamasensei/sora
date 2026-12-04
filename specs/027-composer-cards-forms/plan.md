# Implementation Plan: Composer Stacked Cards and Form Restyle

**Branch**: `027-composer-cards-forms` | **Date**: 2026-12-04 | **Spec**: [spec.md](spec.md)

## Summary

The composer's inside rows (suggestions, picked command, attachment) move into one tray card stacked above the
pill: inset 16 dp each side, one tone below the composer's surface, its bottom tucked 24 dp under the pill (painted
behind it). Forms get one look from `app/lib/app/theme.dart` (input decoration, segmented button, switch, checkbox,
dropdown menu, date/time pickers) plus one shared `LabeledField` (label above the field) in
`app/lib/core/widgets/labeled_field.dart`; every `labelText:` moves to it. Long sheets pin their primary action below
the scrolling body.

## Technical Context

**Language/Version**: Dart 3 / Flutter · **Dependencies**: material_ui (theme), no new ones
**Testing**: flutter_test widget tests on touched screens · **Platform**: Android, desktop, web
**Constraints**: composer pixel-identical; light + dark; text scale 2.0 without overflow

## Design values (from the composer)

| Element | Value |
|---|---|
| Field fill | `colorScheme.surfaceContainerHigh` (composer) |
| Field radius | 20 |
| Border at rest | none |
| Focus | 1.5 dp `primary` ring, same radius |
| Error | 1 dp `error` ring (1.5 focused), message below |
| Label | `labelLarge`, `onSurfaceVariant`, 6 dp above field |
| Padding | 16 h / 14 v |
| Segmented | stadium track, no side, selected = `secondaryContainer`, no check icon |
| Switch | no track outline |
| Checkbox | radius 6, no side, unchecked fill `surfaceContainerHighest` |
| Menus / pickers | radius 20/28, `surfaceContainerHigh` |
| Tray | inset 16, `surfaceContainer`, radius 20 top, 24 dp tucked under the pill |

## Constitution Check

I Evidence (owner request + QA: Save unreachable) PASS · II Smallest change: theme-level look, one label widget,
one tray PASS · III Privacy n/a · IV One codebase: theme shared by all platforms PASS · V Plain words: no new text PASS.

## Structure

`app/lib/app/theme.dart`, `app/lib/core/widgets/labeled_field.dart` (new), `app/lib/features/chat/view/chat_view.dart`,
every screen with `labelText:` or `SegmentedButton`, long sheets (`finance/view/widgets/txn_sheet.dart`, others found).
