# Sorarin Constitution

## Core Principles

### I. Evidence Before Conclusions
A cause, diagnosis or "done" MUST rest on data gathered in the session: logs, measurements, test
output or a reproduction. When the data is missing, collect it first (measure, reproduce, A/B);
if it cannot be collected, say it is unproven and what is missing. Code MUST NOT change on an
unproven cause. Performance claims MUST come from measurements on the target device.
Rationale: guessed fixes on a voice + hardware stack cost hours of rebuilds and hide real bugs.

### II. Smallest Complete Change
Reuse what the codebase already has (helpers, widgets, theme, protocol messages) before adding
anything. No abstraction, option or "for later" code nobody asked for. A change MUST still reach
every caller, test and fixture it affects, and new non-trivial logic leaves one small test.
Shared looks live in the app theme and shared widgets, never restyled per screen.
Rationale: one maintainer, three devices; less code is less to keep consistent.

### III. The Owner's Privacy
Speech MUST pass the owner's voice check before it leaves the device for STT (a cut-in over
Sora's own voice included). One exception: Live voice mode, which the owner opens themselves,
streams the mic to the live provider without the check while that mode is on; the mic closes with
it, and the checked pipeline stays the fallback (specs/034-gemini-live-voice). Provider keys MUST NOT ship in the app: AI calls go through the
Sorarin server with the session token. Per-account data on the server is sealed (AES-256-GCM).
Location, mic and screen are used only while needed, never held "just in case".
Rationale: Sora hears and sees the owner's life; trust is the product.

### IV. One Codebase, Every Device
Logic lives once. Sora's brain (the tool loop and every tool that does not need the device) lives on the
Sorarin server; shared device logic (voice loop, Live client, wake/VAD/voiceprint wrappers) lives in shared Dart
(`app/lib/features/assistant/engine/`). Phone, desktop and web folders hold only device-specific code. A change to
a shared contract (`/chat` events, device tools) MUST update the server and every app side in the same change.
Rationale: divergent copies are where the phone-only bugs come from.

### V. Plain Words in the User's Language
Everything a user reads or hears MUST be in their own language, in everyday words: the app's
screens follow the app language (Indonesian, English, Japanese, Portuguese), and Sora's replies
follow the language the owner last spoke or wrote. Errors are told plainly in that language
("lagi nggak bisa dibuka, coba lagi nanti", "can't open that right now, try again later"), never as
codes, HTTP statuses, URLs or service names. End users MUST never be asked to do technical steps.
Instructions written only for the model (prompts, tool names, tool texts) are not user-facing and
are English (specs/043).
Rationale: Sora is a companion for non-technical people, whatever language they speak.

## Build & Cost Constraints

- The dev laptop has 8 GB RAM and 4 threads: phone builds are arm64-only; never a full test suite from a
  subagent, only the tests affected by the change.
- The app has no Rust. Signal processing uses OS features and plugins; our own native code is limited to small
  platform channels.
- Paid APIs (per call, token or credit): fetch live pricing, run ONE real sample and read its cost,
  only then compute totals; batch jobs stop above a budget.

## Development Workflow

- `main` is protected: work on a branch, merge through a PR.
- Features follow Spec Kit (specify → plan → tasks → implement); small fixes and config tweaks do not.
- Show app changes on the phone with one attached `flutter run` and hot reload/restart; rebuild only
  for native, plugin, asset or manifest changes.

## Governance

This constitution overrides other practice docs where they conflict; `AGENTS.md` and `CLAUDE.md`
hold the runtime detail. Amendments are made in a PR that updates this file with a version bump:
MAJOR for removing or redefining a principle, MINOR for a new principle or section, PATCH for
wording. Every plan's Constitution Check MUST name any principle it bends and why.

**Version**: 4.0.0 | **Ratified**: 2026-11-30 | **Last Amended**: 2026-12-13 (043: principle V multi-language)
