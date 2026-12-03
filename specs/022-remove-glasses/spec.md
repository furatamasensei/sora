# Feature Specification: Remove the glasses hardware from Sora

**Feature Branch**: `refactor/remove-glasses`

**Created**: 2026-12-04

**Status**: Implemented

**Input**: The glasses now live in the private repo `furatamasensei/sora-glasses` (firmware + wire protocol with
history; it pins `sora-core` at commit 6585402 as a git dependency). Sora is an AI assistant app for Android,
desktop and web, not ESP32 glasses. Remove every glasses-only piece from this repository, keeping the phone and
computer behaviour unchanged.

## Clarifications

### Session 2026-12-04

- Q: Does the server need changes? A: No. The server keeps its glasses endpoints for the other repo; this app simply
  stops calling them.
- Q: Do the camera tools (`lihat_kamera`, `ambil_foto`) go away? A: No. They already work with the computer's own
  webcam; only the glasses camera source, the board pin/mark flow and its SD-card save go away.
- Q: What happens to the Bluetooth permission and plugin? A: Both existed only for the glasses link; they are removed
  with it.
- Q: Are old specs and plans rewritten? A: No. They are history; only current-feature docs (README, AGENTS.md,
  docs/reset-state.md) change.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - The computer assistant still answers (Priority: P1)

A user on a computer signs in and talks to Sora through the laptop microphone and speaker exactly as before.

**Why this priority**: This is the live desktop product; the removal must not regress it.

**Independent Test**: Rust hub tests for the laptop mic, wake word, barge-in and chat still pass; a manual run with
`flutter run -d windows` shows the same home page and replies.

**Acceptance Scenarios**:

1. **Given** a computer with a mic, **When** the user speaks after the wake word, **Then** Sora answers through the
   computer speaker and the chat shows the same events as before.
2. **Given** a computer with a webcam, **When** the user asks "ini apa", **Then** the webcam photo is attached.
3. **Given** no glasses anywhere, **When** the desktop app starts, **Then** no serial port, BLE scan or presence
   probe runs.

---

### User Story 2 - The phone assistant still answers (Priority: P1)

A user on Android talks to Sora with the phone's own mic and gets replies through the phone speaker, with the same
permissions and onboarding minus Bluetooth.

**Independent Test**: Phone hub tests for the ear, barge-in, owner voice and chat pass; onboarding widget tests show
no Bluetooth or glasses step.

**Acceptance Scenarios**:

1. **Given** a phone with the microphone granted, **When** the user talks to Sora, **Then** the phone listens and
   answers without any Bluetooth link.
2. **Given** first run, **When** onboarding asks for permissions, **Then** it never asks for Bluetooth and has no
   glasses step.

---

### User Story 3 - No glasses code remains (Priority: P2)

A maintainer builds the workspace and the app without `firmware/`, `protocol/`, the glasses feature or BLE
dependencies.

**Independent Test**: `cargo check --workspace`, `cargo hakari generate`, `flutter analyze` and the affected test
files pass with no reference to glasses in the source tree (`rg -i 'glasses|kacamata'` only hits history docs).

**Acceptance Scenarios**:

1. **Given** the cleaned tree, **When** `cargo metadata` runs, **Then** `protocol` and `firmware` are not members.
2. **Given** the cleaned app, **When** `flutter pub get` runs, **Then** `universal_ble` is gone from the lockfile.

### Edge Cases

- A paired-glasses entry still on the server: the app simply never lists or calls it.
- A user with an old voiceprint: unchanged, it is still applied to the phone/desktop assistant.
- A workspace build for Android: the removed crates must not leave features that break the cross-compile.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The workspace MUST NOT contain `firmware/`, `protocol/` or `host/examples/glasses_log.rs`.
- **FR-002**: `core` MUST provide the PCM rate and WAV wrapper it used to import from `protocol`; no behaviour
  change in STT, voiceprint, AEC or claim.
- **FR-003**: The desktop hub MUST keep the laptop mic/speaker pipeline and MUST NOT open a serial port, scan for a
  BLE beacon, dial a WiFi link, pin board camera frames, show board/WiFi/BLE settings or offer glasses pairing.
- **FR-004**: The phone hub MUST keep its ear, voice check, barge-in and tools; it MUST NOT expose the glasses
  verification command or an "ear" flag tied to a Bluetooth link.
- **FR-005**: The app MUST NOT contain the glasses pages, pairing, repository, bridge, routes, onboarding step,
  device row, Bluetooth capability or the `glassesEnabled` switch.
- **FR-006**: Every user-facing string removed with those screens MUST be removed from all four ARB files; remaining
  strings unchanged.
- **FR-007**: The server-facing glasses calls MUST no longer be made from this app; the server itself is untouched.
- **FR-008**: Docs that describe current features MUST stop presenting the glasses as available; historical specs
  stay.

### Key Entities

- **Pcm**: the 16 kHz mono sample rate and WAV header used by STT and the voice model.
- **Hub**: the computer's single-mic assistant state machine.
- **Phone actor**: the phone's ear/brain, now always its own microphone.

## Success Criteria *(mandatory)*

- **SC-001**: `rg -i 'kacamata|glasses' core host app/lib/app app/lib/features/assistant app/native/hub/docs/reset-state.md`
  finds only comments where a device list is generic, or nothing.
- **SC-002**: The listed Rust and Flutter tests pass after the change.
- **SC-003**: Desktop settings show only the assistant section under Developer tools; the phone onboarding has no
  Bluetooth request.

## Assumptions

- The glasses repo keeps the wire protocol, firmware and the core commit it needs (6585402).
- No server change is required in this feature.
- The phone's Bluetooth permissions are no longer declared; Android users who granted them earlier keep an unused
  grant.
