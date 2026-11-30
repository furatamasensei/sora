# Implementation Plan: Sora as the phone's default assistant (overlay)

**Branch**: `002-default-assistant` | **Date**: 2026-11-30 | **Spec**: [spec.md](spec.md)

## Summary

Register Sora as an Android `VoiceInteractionService`. The assistant gesture opens a `VoiceInteractionSession` whose
window is a small native card at the bottom. The session captures the screen (screenshot, visible text, the app's web
link) and hands it to the running Flutter engine over a method channel; Dart forwards it to the Rust hub, which opens
the mic for the session (even out of foreground / with glasses linked), listens at once, and exposes the screenshot as
the camera source "layar" (core's `lihat_layar`) and the screen text/link in the prompt. Dart relays Sora's view
(state, heard, reply) back to the card. A new core tool `baca_halaman` reads a page's text.

## Technical Context

**Language/Version**: Kotlin (Android), Dart/Flutter 3, Rust 2024 (core, hub)
**Primary Dependencies**: Android `android.service.voice`, `android.app.role.RoleManager`; rinf signals; ureq (core)
**Storage**: none new (screen data lives in memory for the session only)
**Testing**: `cargo test -p yui-core --lib` (baca_halaman, page text), `cargo test -p hub` (mic decision),
`flutter test` for the assist bridge; on-device check per quickstart
**Target Platform**: Android 10+ (arm64 test phone)
**Project Type**: mobile app + shared Rust core
**Performance Goals**: card visible < 1 s after the gesture (SC-001)
**Constraints**: one brain (the running engine/hub); no capture outside a session (FR-010); no SYSTEM_ALERT_WINDOW
**Scale/Scope**: one user

## Constitution Check

- I. Evidence: on-device checks for each story (quickstart); timing measured for SC-001. PASS
- II. Smallest change: reuses `lihat_layar`/"layar" camera source, `PhoneView`, existing tools; the only new tool is
  `baca_halaman`. PASS
- III. Privacy: screen read only during an assist session; held in memory, dropped on close; owner voice check still
  applies to what the mic hears. PASS
- IV. One codebase: page reading lives in core (laptop and glasses can use it too). PASS
- V. Plain Indonesian: card texts and errors in plain Indonesian. PASS

## Project Structure

### Documentation (this feature)

```text
specs/002-default-assistant/
├── plan.md  research.md  data-model.md  quickstart.md  contracts/assist-channel.md  tasks.md
```

### Source Code (repository root)

```text
app/android/app/src/main/AndroidManifest.xml          # assist + session + recognition services
app/android/app/src/main/res/xml/assist_service.xml    # voice-interaction-service metadata
app/android/app/src/main/kotlin/com/yui/yui_companion/
├── SoraAssistService.kt        # VoiceInteractionService
├── SoraSessionService.kt       # VoiceInteractionSessionService
├── SoraSession.kt              # card window, screenshot + AssistStructure text + webUri, channel to Dart
├── SoraRecognitionService.kt   # stub (required for the assistant to be selectable)
└── MainActivity.kt             # keeps a reference to the engine for the session; `yui/assist` channel
app/lib/features/assistant/engine/assist_bridge.dart   # channel <-> PhoneCommand::Assist*, view relay
app/lib/features/settings/...                          # "Jadikan Sora asisten default" row (+ onboarding)
app/native/hub/src/signals/mod.rs                      # PhoneCommand::Assist{on}, AssistScreen (binary jpeg)
app/native/hub/src/actors/phone/{mod.rs,host.rs}       # session mic, Awake at once, "layar" source, screen in sysinfo
core/src/page.rs, core/src/tools.rs                    # baca_halaman
```

**Structure Decision**: Android glue in Kotlin, logic in the existing Dart/Rust layers, page reading in core.

## Complexity Tracking

| Item | Why needed | Simpler alternative rejected because |
|------|------------|--------------------------------------|
| Native card (Kotlin) instead of Flutter | rinf's hub talks to one Dart isolate | a second Flutter engine needs a full message relay |
