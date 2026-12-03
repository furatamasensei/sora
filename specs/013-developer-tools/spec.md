# Feature Specification: Developer tools switch

**Feature Branch**: `feat/devtools-archive`

**Created**: 2026-12-03

**Status**: Implemented

**Input**: User description: "Split developer configuration from user configuration behind a Developer tools switch
in Settings, off by default and persisted on the device."

## User Scenarios & Testing *(mandatory)*

### User Story 1 - A plain Settings page for everyday users (Priority: P1)

A user opens Settings and sees only the rows that shape their own experience: profile, usage, default assistant,
spoken replies, wake word, owner voice, permissions, linking a computer, theme and language. Technical details
(providers, models, voice threshold, logs, cost/reload controls, USB/WiFi/BLE sections and engine extras) do not
appear.

**Why this priority**: The app is made for non-technical people; technical rows invite mistakes and support
questions.

**Independent Test**: Open Settings with a fresh install and confirm no technical row is present.

**Acceptance Scenarios**:

1. **Given** a fresh install, **When** the user opens Settings, **Then** the Developer tools switch is off and no
   developer section is shown.
2. **Given** the switch is off, **When** the user opens Settings again, **Then** the switch is still off (device
   preference).

---

### User Story 2 - An owner who needs the technical rows can turn them on (Priority: P2)

The owner turns on Developer tools at the bottom of Settings; the technical sections appear immediately below the
switch, without restarting the app.

**Why this priority**: Development and support still need providers, logs and device links.

**Independent Test**: Toggle the switch and verify the advanced section and engine extras appear and disappear at
once, and the choice survives an app restart.

**Acceptance Scenarios**:

1. **Given** Developer tools is off, **When** the user turns it on, **Then** the developer sections appear below
   the switch without a restart.
2. **Given** Developer tools is on, **When** the user turns it off, **Then** the developer sections disappear and
   user rows (wake word, owner voice, language, theme, usage, account) stay.
3. **Given** Developer tools is on, **When** the app restarts, **Then** it is still on.

### Edge Cases

- The engine view is not ready yet (null): the switch and the user rows still render.
- No developer section applies (no providers, no extra settings): the switch still renders and toggles cleanly.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Settings MUST show a Developer tools switch at the bottom, off by default.
- **FR-002**: The switch MUST be persisted on the device and restored on the next launch.
- **FR-003**: While the switch is off, Settings MUST hide every developer row: AI/STT/TTS providers and models,
  the voice threshold slider, logs, cost displays, reload-environment controls, the USB/WiFi/BLE device sections
  and any engine-provided extra settings.
- **FR-004**: While the switch is off, Settings MUST keep the user rows visible: profile and usage, default
  assistant, spoken replies, wake word, owner voice, permissions, link a computer, theme and language.
- **FR-005**: Turning the switch on or off MUST update the page immediately, with no restart.

### Key Entities

- **Developer tools preference**: a device-local boolean, default false.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A new user sees zero technical rows in Settings.
- **SC-002**: The developer sections appear within the same interaction that turns the switch on (no restart).
- **SC-003**: The preference survives an app restart in 100% of launches.

## Assumptions

- The switch is device-local, not synced to the account: a borrowed phone should not show developer rows.
- AWARE/STT/TTS providers and models are already rendered inside the Advanced section; hiding that section hides
  them.
- Engine extras are the platform-provided settings sections (on a computer: USB, WiFi and BLE device sections).
