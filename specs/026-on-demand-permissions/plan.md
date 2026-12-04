# Implementation Plan: Short Onboarding, Permissions When Needed

**Branch**: `026-on-demand-permissions` | **Date**: 2026-12-04 | **Spec**: [spec.md](spec.md)
**Input**: Feature specification from `/specs/026-on-demand-permissions/spec.md`

## Summary

Onboarding shrinks to welcome → done on every platform. Permissions move to the moment of use through one
`PermissionGate`: it is asked with the capability keys an action needs, shows a full-screen explanation page built
from the onboarding's own frame (orb in the permission's shape, Sora's clip, Allow / Not now), then the system
dialog, and answers whether everything is granted. Phone tools declare the permissions they need and run through the
gate; voice mode, voice recording and reminders call it directly. A refusal throws the tool's plain reason (Sora says
it) or shows a snackbar. Voice recording is offered once at the first voice-mode use. The default-assistant row
already exists in Settings, so only the onboarding step goes.

## Technical Context

**Language/Version**: Dart 3 / Flutter (app); Rust for the tool-result wait (host.rs)
**Primary Dependencies**: permission_handler, flutter_bloc, go_router, shared_preferences (all already used)
**Storage**: SharedPreferences (`onboarded` exists; new `voice_offered`)
**Testing**: flutter_test widget/unit tests (`flutter test <file>`)
**Target Platform**: Android phone first; desktop and web keep working with the shorter onboarding
**Project Type**: mobile + desktop app (Flutter) over a Rust hub
**Performance Goals**: explanation page opens within one frame of the action; no added startup work
**Constraints**: no new dependency; reuse onboarding visuals and clips; no permission held "just in case"
**Scale/Scope**: 8 capability keys, 8 phone tools, onboarding page, chat voice button, settings, reminders

## Constitution Check

- **I. Evidence**: the problem is user feedback (long onboarding) and a measured bug (typed chat silent without the
  mic, reproduced on the phone today). PASS.
- **II. Smallest Complete Change**: one gate reused by every caller; the explanation page reuses the onboarding frame
  (extracted, not copied); clips and orb shapes reused; Settings' assistant row reused. PASS.
- **III. Privacy**: strengthened: mic, location, contacts are asked only when used. PASS.
- **IV. One Codebase**: permissions are a phone concern (Android); desktop keeps the OS asking. Shared onboarding
  step list changes for all platforms in one function. PASS.
- **V. Plain words**: new texts in all four ARB files, everyday words. PASS.

No violations; Complexity Tracking empty.

## Project Structure

### Documentation (this feature)

```text
specs/026-on-demand-permissions/
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/permission-gate.md
└── tasks.md            # /speckit-tasks
```

### Source Code (repository root)

```text
app/lib/
├── features/onboarding/view/
│   ├── onboarding_page.dart        # steps → welcome, done; frame extracted
│   ├── onboarding_frame.dart       # NEW: orb + glow + sliding body + actions (shared)
│   └── permission_page.dart        # NEW: full-screen explanation for N capability keys
├── features/assistant/
│   ├── engine/engine.dart          # PermissionGate hook: ensure(keys), ensureMic via it
│   ├── engine/phone_engine.dart    # gate wiring; request after the page
│   ├── phone_tools/phone_tool.dart # `permissions` per tool
│   └── phone_tools/phone_tools.dart# run() asks the gate first
├── features/chat/view/chat_view.dart     # voice: gate, then first-use voice offer
├── features/reminders/…, features/finance/… # notifications asked when a reminder is set
├── app/app_cubit.dart              # no permission onboarding / launch permissions page
├── app/router.dart                 # /permission route
└── l10n/app_{id,en,ja,pt}.arb      # new texts
app/native/hub/src/actors/phone/host.rs  # tool result wait 25 s → 90 s (a person answers the page)
app/test/ …                          # gate, tools, onboarding steps, voice offer
```

**Structure Decision**: Flutter feature folders as they are; two new widgets under onboarding (they share its frame).

## Complexity Tracking

None.
