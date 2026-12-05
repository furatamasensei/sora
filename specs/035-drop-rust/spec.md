# Feature Specification: Drop Rust from the Sora app

**Feature Branch**: `035-drop-rust`

**Created**: 2026-12-05

**Status**: Draft

**Input**: User description: "Drop Rust from the Sora app. Source design (approved by owner): docs/superpowers/specs/2026-12-05-drop-rust-design.md. Brain moves to the Sorarin server (/chat, stateless device_call round-trip); signal processing (AEC, NS, VAD, wake word, voiceprint) stays in the app via Kotlin + ONNX; one Dart Gemini Live client; local whisper removed; phone ships first, desktop may trail; server goes straight to production."

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Phone chat and tools answered by the server brain (Priority: P1)

A phone user types or speaks to Sora. Every answer, including ones that use their lists, notes, memory, finance,
agenda, connectors and Google integrations, comes from the server, exactly as on the web. When an answer needs the
phone itself (set an alarm, call, message, play music, navigate, read location), the server asks the phone, the
phone does it, and Sora finishes the answer.

**Why this priority**: it removes the on-device brain, the largest part of what makes the app heavy, and it is the
first slice that ships on its own.

**Independent Test**: on a phone build with the new chat path, ask questions that hit each server tool and each
phone tool; every answer arrives and every phone action happens.

**Acceptance Scenarios**:

1. **Given** a signed-in phone user, **When** they ask "apa agenda besok?", **Then** Sora answers from their agenda.
2. **Given** a signed-in phone user, **When** they ask "pasang alarm jam 6", **Then** the alarm is set and Sora
   confirms it.
3. **Given** a phone tool that fails (permission denied), **When** Sora asked for it, **Then** Sora says it could
   not do it and the chat stays usable.

---

### User Story 2 - Phone voice works without the native Rust core (Priority: P1)

The phone still wakes on "hai sora", hears the owner over echo and noise, recognises the owner's voice, lets the
owner cut Sora off mid-sentence, and runs Gemini Live voice mode, with no Rust in the build.

**Why this priority**: voice is Sora's main way in; dropping Rust must not lose it. Together with Story 1 it lets the
phone ship Rust-free.

**Independent Test**: on the phone, say the wake phrase with music playing, speak a request, interrupt the reply,
then start Live voice mode; each works.

**Acceptance Scenarios**:

1. **Given** the phone idle with media playing, **When** the owner says "hai sora", **Then** Sora wakes.
2. **Given** Sora speaking, **When** the owner talks over her, **Then** she stops and listens.
3. **Given** a voiceprint saved, **When** another person says the wake phrase, **Then** Sora treats them as not the
   owner, as today.
4. **Given** Live voice mode, **When** the owner talks, **Then** the conversation runs as it does today.

---

### User Story 3 - Fast, light builds (Priority: P2)

A developer builds and runs the app without a Rust toolchain.

**Why this priority**: the owner's stated pain: builds take too long and the app is heavy.

**Independent Test**: on a clean machine with Flutter only, the phone debug build runs on the device.

**Acceptance Scenarios**:

1. **Given** a machine without Rust, **When** the phone app is built, **Then** the build succeeds.
2. **Given** the repository, **When** it is searched for Rust sources and manifests, **Then** none remain.

---

### User Story 4 - Desktop parity (Priority: P3)

The desktop app keeps wake word, voice turns, Live voice, camera, screenshot and the browser-extension bridge, with
the brain on the server like the phone. It may ship one step after the phone.

**Why this priority**: desktop has fewer users; the owner accepts it trailing the phone.

**Independent Test**: on Windows, wake Sora, ask for a screenshot description, use the browser extension.

**Acceptance Scenarios**:

1. **Given** the desktop app, **When** the owner asks "lihat layarku", **Then** Sora describes the screen.
2. **Given** the browser extension installed, **When** Sora runs a browser task, **Then** it completes as today.

### Edge Cases

- The phone loses connection between the server's device request and the phone's answer: the turn ends; the user
  can ask again.
- The app is closed while a device action is pending: nothing is resent; no duplicate action happens later.
- The server rejects a device tool the app did not declare: the model is never offered it.
- A deployed older app build talks to the updated server: it keeps working (changes are additive).
- No wake-word model is available on the device: voice still works by tapping the orb; the wake word is reported
  missing as today.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Phone and desktop chat MUST go through the server chat endpoint, the same one the web app uses.
- **FR-002**: The server MUST offer every tool the on-device brain offers today (lists, memos, memory facts, debts,
  finance, agenda, connectors, Google integrations, page/attachment reading, calculation, place lookup, slash
  commands, rich UI answers, sheet check, secret redaction).
- **FR-003**: The app MUST declare which device tools it can run; the server MUST offer the model only those.
- **FR-004**: When the model calls a device tool, the server MUST end the turn with a device request and keep no
  turn state; the app MUST run the tool and continue the conversation with a new chat request carrying the result.
- **FR-005**: The app MUST NOT call any AI provider directly; all AI calls go through the server with the user's
  session.
- **FR-006**: The app MUST keep echo cancellation, noise suppression, voice activity detection, wake word and owner
  voiceprint on the device.
- **FR-007**: Gemini Live voice MUST run through one shared client for phone, desktop and web.
- **FR-008**: Speech-to-text MUST use the server's cloud transcription; the local transcription option is removed.
- **FR-009**: The repository MUST contain no Rust crates, manifests or Rust build steps in CI.
- **FR-010**: Server changes MUST be additive so deployed app builds keep working.
- **FR-011**: Barge-in, LAN claim between the owner's devices and the browser-extension bridge MUST keep working.
- **FR-012**: Logic MUST exist once: no tool or voice-loop logic duplicated between phone, desktop, web and server.

### Key Entities

- **Device tool declaration**: names of device tools the app can run, sent with each chat request.
- **Device request**: tool name, arguments and call id, the last event of a turn that needs the device.
- **Device result**: call id and result text, carried in the next chat request.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: An incremental phone debug build after a Dart change takes under 2 minutes (today a Rust-touching build
  takes 25+ minutes worst case).
- **SC-002**: The phone release package is at least 30% smaller than today's.
- **SC-003**: Every feature listed in User Stories 1 and 2 works on the test phone in one manual pass by the owner.
- **SC-004**: The server holds no open connection or stored state for a turn waiting on a device action.
- **SC-005**: Zero Rust source files remain in the repository.

## Assumptions

- The server stores (lists, memos, memory, debts, finance, connectors, integrations) are already server-synced; no
  data migration is needed.
- Server changes deploy straight to production; the owner tests.
- Custom native platform code (Kotlin, and per-OS desktop code) is acceptable.
- The `sora` CLI (`code/`, parked spec 033) is removed with the Rust workspace; spec 033 stays.
- Phone ships first; desktop may trail by one release.
