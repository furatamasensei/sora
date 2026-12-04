# Implementation Plan: Location on demand, no hardcoded town

**Branch**: `001-location-on-demand` | **Date**: 2026-11-30 | **Spec**: [spec.md](spec.md)
**Input**: Feature specification from `specs/001-location-on-demand/spec.md`

## Summary

Replace the phone's endless GPS stream with single fixes taken when something needs the position, reuse a fix for
~10 minutes, let ordinary turns read only the cached fix, let the glasses ask the phone through the tool-call channel
they already use, and derive the town name from the position instead of `LOKASI=Sukamaju`.

## Technical Context

**Language/Version**: Rust 2024 (core, hub, firmware), Dart/Flutter 3 (app)
**Primary Dependencies**: geolocator (Dart, already used), ureq (core HTTP), rinf signals, esp32-nimble (firmware BLE)
**Storage**: in-memory cache only (fix + town, per device)
**Testing**: `cargo test -p sora-core --lib`, `cargo test -p hub`, `flutter test <file>`, firmware build check
**Target Platform**: Android phone (arm64), ESP32-S3 glasses, Windows/Linux laptop
**Project Type**: mobile app + shared Rust core + firmware
**Performance Goals**: a fix within 8 s or give up; no GPS between requests
**Constraints**: location permission "while in use" only; the phone's foreground service keeps fixes possible with
the screen off; glasses BLE call timeout as today
**Scale/Scope**: one user, three devices

## Constitution Check

- I. Evidence: verified today that the stream lives in `phone_engine.dart:182` and that `PhoneHost` lacks `location()`;
  the result is checked on the phone (indicator, logs). PASS
- II. Smallest change: reuses the existing Dart tool channel (`run_extra` / BLE `call`), no new wire message. PASS
- III. Privacy: location used only while needed (this feature's point). PASS
- IV. One codebase: the cache and town lookup live in `core`; phone and firmware only supply a fix. PASS
- V. Plain Indonesian: unknown position → Sora asks for the area in plain words. PASS

## Project Structure

### Documentation (this feature)

```text
specs/001-location-on-demand/
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/lokasi_sekarang.md
└── tasks.md
```

### Source Code (repository root)

```text
core/src/lib.rs            # Host: location() (may fetch) + location_cached() (never fetches)
core/src/place.rs          # new: Fix cache (10 min) + town via Nominatim reverse, shared by every host
core/src/agent.rs          # prompt + STT hint read the cache / town; no LOKASI fallback text
core/src/tools.rs          # cari_tempat: fresh fix, else query as said
core/src/config.rs         # LOKASI optional
app/native/hub/phone.env   # drop LOKASI
app/native/hub/src/actors/phone/host.rs   # location(): cache, else run_extra("lokasi_sekarang")
app/lib/features/assistant/phone_tools/   # hidden LocationTool (one getCurrentPosition)
app/lib/features/assistant/engine/phone_engine.dart  # stream removed; one fix sent on connect
firmware/src/engine.rs, firmware/src/phone.rs  # location(): fresh push, else phone::call("lokasi_sekarang")
```

**Structure Decision**: shared logic in `core`, device code only fetches a fix.

## Complexity Tracking

None.
