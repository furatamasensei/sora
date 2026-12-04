# Specification analysis: Remove the glasses hardware

**Date**: 2026-12-04 | **Spec**: [spec.md](./spec.md) | **Plan**: [plan.md](./plan.md) | **Tasks**: [tasks.md](./tasks.md)

## Consistency

| Requirement | Where implemented | Status |
| --- | --- | --- |
| FR-001 no firmware/protocol | `firmware/`, `protocol/`, `host/examples/glasses_log.rs` deleted; root manifest members | done |
| FR-002 PCM in core | `core/src/pcm.rs`, all `protocol::MIC_RATE/wav` callers | done |
| FR-003 desktop hub | `host/src/hub.rs` single laptop ear; `link`/`presence`/`ears` deleted; no serial/BLE/WiFi/pairing/standalone | done |
| FR-004 phone hub | `VerifyGlasses`, `PhoneVerdict`, `PhoneCommand::Ear`, `PhoneView::ear` removed | done |
| FR-005 app feature | `features/glasses`, bridge, routes, providers, Bluetooth capability, `glassesEnabled` removed | done |
| FR-006 strings | removed keys from all four ARBs; `flutter gen-l10n`; `flutter analyze` clean | done |
| FR-007 server calls | the app no longer calls `/devices` or `/devices/pair-code`; server untouched | done |
| FR-008 docs | README, AGENTS.md, CONTRIBUTING.md, SECURITY.md, docs/reset-state.md, CI templates | done |

## Constitution check

- Evidence: every removed symbol was traced with `rg -i 'glasses|kacamata'` before deletion; the remaining
  matches are the README pointer to the new repo and historical `specs/`/`docs/superpowers/`.
- Smallest complete change: `pairing::{SERVER, on_server}`, camera tools, phone tools and the laptop voice
  pipeline stay; only the board's own pieces leave.
- Privacy and plain Indonesian: unchanged.
- Build cost: removing `serialport`, `btleplug`, `universal_ble`, `network_info_plus` and the protocol crates
  shrinks the graph; `cargo hakari generate` is required at the gate because unified features moved.

## Findings

- No duplicate or conflicting tasks; all tasks map to a requirement.
- `Cargo.lock` still names `protocol` until the integrator runs `cargo check --workspace` (no lock tool is
  available to an agent that may not build); this is expected and listed in the report.
- Tests that referenced removed bindings/signals were updated; the pure-BLE bridge test was deleted with the bridge.
