# Implementation Plan: Remove the glasses hardware from Sora

**Branch**: `refactor/remove-glasses` | **Date**: 2026-12-04 | **Spec**: [spec.md](./spec.md)

## Summary

Delete the ESP32 glasses from this repository: the firmware crate, the shared wire protocol crate, the host's
serial/WiFi link, BLE presence beacon, board camera pinning and standalone mode, the app's glasses pages, pairing,
BLE bridge and Bluetooth permission, and the docs that present them as current. The live phone and computer
assistant keep working from their own mics, speakers and webcams. Every deletion is proven glasses-only with `rg`
first; shared helpers (server settings, PCM rate, WAV wrapper, phone tools, camera tools) move into `sora-core` or
stay.

## Technical Context

- Rust 2024 workspace: `core`, `host`, `app/native/hub`, `workspace-hack`; `firmware` is excluded and `protocol`
  is a member. Removing `protocol` changes unified features, so `cargo hakari generate` runs at the end.
- Flutter (Dart 3.14), rinf signals: Rust structs generate Dart bindings with `rinf gen`; localization with
  `flutter gen-l10n` (four ARBs).
- Desktop voice: `host/src/hub.rs` state machine over `sora-host`; phone voice: `app/native/hub/src/actors/phone`.
- Tests: Rust unit tests in the touched modules; Flutter widget/unit tests next to the existing ones. The
  integrator runs all of them; this change runs none.

## Constitution Check

- Evidence: every removed symbol is traced with `rg` to the glasses link, presence beacon, board protocol or app
  feature before deletion.
- Smallest complete change: shared pieces (PCM rate, WAV, `pairing::on_server`, camera tools, phone tools) are kept
  or moved, never rewritten.
- Privacy: no change to provider routing, voice checks or sealed storage.
- Three devices: the shared core stays the single brain for phone and computer; the wire format leaves with the
  glasses repo that owns it.
- Plain Indonesian: kept.
- No new dependency; removing `universal_ble`, `serialport`, `btleplug` and the protocol crates reduces the graph.

## Project Structure

### Documentation (this feature)

```text
specs/022-remove-glasses/
  spec.md
  plan.md
  tasks.md
  analysis.md
```

### Source

```text
Deleted: firmware/, protocol/, host/examples/glasses_log.rs, host/src/{link,presence,ears}.rs,
         app/lib/features/glasses/**, app/lib/features/assistant/engine/glasses_bridge.dart,
         app/test/features/glasses/
Moved:   protocol::{MIC_RATE, wav} -> core/src/pcm.rs; pairing::on_server stays in core/src/pairing.rs
Rust:    core/src/{voice,vad,speech,agent,aec,tools,lib}.rs, host/src/{lib,hub,assistant,audio,mic}.rs,
         app/native/hub/src/{signals,actors/{desktop,barge,phone}}
App:     app/lib/{app/{router,services,app},core/config,features/{onboarding,desktop,home,settings,
         assistant/engine}}, four ARB files, pubspec.yaml, AndroidManifest.xml
Tests:   host/src/hub.rs, host/src/assistant.rs, core/src/{pcm,claim,tools}.rs,
         app/test/{engine_test,features/{onboarding,desktop,settings,home,chat}}
Docs:    README.md, AGENTS.md, docs/reset-state.md
```

## Phase 0: Research decisions

1. **PCM constants**: `protocol::MIC_RATE` (16 kHz) is used by STT, AEC, voiceprint and both Hubs. Move the constant
   and `protocol::wav` into a new `core/src/pcm.rs`; replace imports. No sampling change.
2. **Server settings**: `core/src/pairing.rs` also holds `DEPLOYED`, `SERVER` and `on_server`, used by the phone and
   desktop session env. Keep the module and those items; delete `Qr`, `parse_qr`, `glasses_env`, `unpaired`.
   Renaming the module would touch every caller for no behaviour; keep the name and give it a doc comment that says
   it is the server origin.
3. **Host hub**: `ears` (glasses vs laptop arbitration), `link`, `presence`, board responses, board camera marks,
   WiFi/BLE settings, pairing scan/pairStatus and standalone go. The hub keeps one VAD/Silero/wake detector for the
   laptop mic and the LAN claim with the phone. `Out::Say/SayEnd/NeedPhoto` disappear with the board; the reply sink
   is always the computer speaker and a photo is taken from the webcam when asked.
4. **Phone actor**: `VerifyGlasses`/verification existed only for the glasses' owner check; delete the command,
   verdict signal and Rust helper. The phone is always its own ear when started, so `PhoneCommand::Ear` and
   `PhoneView::ear` go.
5. **Binding regeneration**: run `rinf gen` in `app/` after changing signals; run `flutter gen-l10n` after ARB edits.
6. **Docs**: update the current-feature lines only; old `specs/` and `docs/superpowers/` stay as history.
