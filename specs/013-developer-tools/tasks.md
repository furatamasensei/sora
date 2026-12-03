# Tasks: Developer tools switch

## Phase 1: Setup

- [x] T001 Add `settingsDeveloperTools` and its subtitle to every ARB file

## Phase 2: User Story 1 - plain Settings (P1)

- [x] T002 [US1] Make SettingsPage stateful and load `developer_tools` from SharedPreferences
- [x] T003 [US1] Hide Advanced, the AI hint and engine extras while the switch is off
- [x] T004 [US1] Widget test: developer rows absent by default

## Phase 3: User Story 2 - switch on demand (P2)

- [x] T005 [US2] Render the switch at the bottom and its developer groups below it
- [x] T006 [US2] Persist the toggle and update the page in place
- [x] T007 [US2] Widget test: rows present after toggling, still there after reopening the page
