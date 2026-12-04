# Tasks: Remove the glasses hardware from Sora

Input: [spec.md](./spec.md), [plan.md](./plan.md). Tests are written here and run by the integrator; the
implementing agent runs no build or test.

## Phase 1: Core without the wire protocol (US3)

- [x] T001 [P] [US3] Add `core/src/pcm.rs` (`MIC_RATE`, `wav`, header test), register it in `core/src/lib.rs`.
- [x] T002 [US3] Replace `protocol::{MIC_RATE, wav}` in `core/src/{voice,vad,speech,agent,aec}.rs`.
- [x] T003 [US3] Remove the glasses QR/env/unpaired helpers from `core/src/pairing.rs`; keep the server origin and
  `on_server`; update the module test.
- [x] T004 [US3] `core/src/tools.rs`: drop the `kacamata` camera source and wording; keep webcam/screen camera tools;
  adapt tests. Update generic doc comments in `lib.rs`, `time.rs`, `memos.rs`, `rich_ui.rs`, `place.rs`, `claim.rs`.
- [x] T005 [US3] `core/src/claim.rs`: drop the glasses rank/tests, keep phone > laptop.

## Phase 2: Host without link, presence or board camera (US1)

- [x] T006 [US1] Delete `host/src/{link,presence,ears}.rs`, `host/examples/glasses_log.rs`, the modules and
  `pub use protocol` from `host/src/lib.rs`; drop `protocol`, `serialport`, `btleplug` from `host/Cargo.toml`.
- [x] T007 [US1] `host/src/assistant.rs`: one reply sink (computer speaker), no `speak_on_glasses`, no board
  sysinfo, no board photo mark; webcam/screen photos captured on demand; PCM imports from `sora_core::pcm`.
- [x] T008 [US1] `host/src/hub.rs`: single laptop ear, no link/presence/ports/WiFi/BLE/pairing/standalone; keep
  listen/wake/barge/enroll/chat/claim and the mic watchdog; `View` loses the board fields.
- [x] T009 [US1] `host/src/{audio,mic}.rs`: `sora_core::pcm::MIC_RATE`.

## Phase 3: Hub signals and actors (US1, US2)

- [x] T010 [US2] `app/native/hub/src/signals/mod.rs`: drop pairing/scan/link/presence/info/WiFi/BLE/standalone
  fields, `Connect`/`Disconnect`/`ResetBoard`/`RefreshPorts`/`Wifi*`/`Ble*`, `VerifyGlasses`/`PhoneVerdict`,
  `ScanBlob`, `ApPiece`, `BlePiece`; drop `PhoneView::ear`.
- [x] T011 [US2] `phone` actor: remove verification, `Ear` handling, glasses wording; `MIC_RATE` from `sora_core`.
- [x] T012 [US1] `desktop` actor: snapshot only the remaining fields; no WiFi/BLE/board commands; no scan blob.
- [x] T013 [US2] `barge.rs` and `phone/owner_voice.rs`: `MIC_RATE` import, glasses wording.
- [x] T014 [US3] `app/native/hub/Cargo.toml`: drop the `protocol` dependency; root `Cargo.toml`: drop `protocol`
  member and `firmware` exclude.

## Phase 4: App (US2, US3)

- [x] T015 [US3] Delete `app/lib/features/glasses/`, `glasses_bridge.dart`, `app/test/features/glasses/`; remove the
  repository/provider and routes; remove `glassesEnabled`.
- [x] T016 [US2] Engines: no `pairFeed`, `glassesListening`, `linkText`, Bluetooth capability or availability stream;
  phone `started` from its own flag; desktop settings only the assistant section; onboarding without the Bluetooth
  permission and glasses step; enroll view without the ear line.
- [x] T017 [US3] `pubspec.yaml`: remove `universal_ble`; `AndroidManifest.xml`: remove the Bluetooth permissions.
- [x] T018 [US3] ARBs: remove glasses/pairing/Bluetooth/link/board strings in all four locales; run
  `flutter gen-l10n`; run `rinf gen`.

## Phase 5: Docs and verification (US3)

- [x] T019 [US3] Docs: `README.md`, `AGENTS.md` (board/NVS/xtensa lines; keep the LIBCLANG_PATH prelude),
  `docs/reset-state.md` Board section; `docs/play-billing-setup.md` only if the line is glasses-only.
- [x] T020 [US3] Update tests that referenced removed symbols; add the `pcm` header test.
- [x] T021 [US3] Integrator: `cargo hakari generate`, `cargo check --workspace`, the affected Rust tests,
  `flutter analyze`, the affected Flutter tests, `flutter pub get`.
