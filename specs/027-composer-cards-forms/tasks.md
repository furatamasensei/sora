# Tasks: Composer Stacked Cards and Form Restyle

## Phase 1: Foundational

- [ ] T001 Form look in app/lib/app/theme.dart per plan.md "Design values" (input decoration, segmented, switch, checkbox, dropdown menu, date/time pickers)
- [ ] T002 `LabeledField(label, child)` in app/lib/core/widgets/labeled_field.dart (label above, merged semantics) + test app/test/core/labeled_field_test.dart

## Phase 2: User Story 1+2 - Stacked tray (P1)

- [ ] T003 [US1] Move suggestions, picked command and attachment preview into a tray stacked above the pill in app/lib/features/chat/view/chat_view.dart; the composer field sets `filled: false`
- [ ] T004 [US1] Test: pill height equal with/without suggestions, picked command, attachment in app/test/features/chat/chat_view_test.dart

## Phase 3: User Story 3 - Forms (P1)

- [ ] T005 [P] [US3] Replace every `labelText:` with `LabeledField` across app/lib/features/** (keep hints/prefix icons)
- [ ] T006 [P] [US3] `showSelectedIcon: false` on every `SegmentedButton` in app/lib/features/**
- [ ] T007 [US3] Update tests that find fields by label text

## Phase 4: User Story 4 - Reachable Save (P2)

- [ ] T008 [US4] Pin the primary action below the scrolling body in app/lib/features/finance/view/widgets/txn_sheet.dart and other long form sheets

## Phase 5: Polish

- [ ] T009 flutter analyze touched files; affected tests; screenshots on the phone (light/dark)
