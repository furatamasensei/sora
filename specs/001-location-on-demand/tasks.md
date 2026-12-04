# Tasks: Location on demand, no hardcoded town

**Input**: Design documents from `specs/001-location-on-demand/`
**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/lokasi_sekarang.md, quickstart.md
**Tests**: included (the project works test-first for new logic).

## Phase 1: Setup

- [x] T001 Confirm the build rules before any phone build: cargokit patch present, arm64 only (AGENTS.md)

## Phase 2: Foundational (blocks every story)

- [x] T002 Write failing tests for the shared fix cache in core/src/place.rs: fresh under 10 min, stale after,
  cached read never fetches, town dropped when the fix changes (data-model.md Fix.at, Town.name)
- [x] T003 Implement core/src/place.rs: `Place` holding the last Fix (data-model.md Fix.lat, Fix.lon, Fix.at) and its
  Town (data-model.md Town.name); `fix(fetch)` returns a fresh cached fix or calls `fetch`; `cached()` never fetches;
  `town(http)` reverse-geocodes once per fix via Nominatim (research.md "Town name"); register `mod place` in
  core/src/lib.rs
- [x] T004 Add `fn location_cached(&self) -> Option<(f64, f64)>` to `Host` in core/src/lib.rs, default `self.location()`
- [x] T005 Make `LOKASI` optional in core/src/config.rs (`lokasi: Option<String>`), update its tests and every use

## Phase 3: User Story 1 - Places near where I am (P1) 🎯 MVP

**Goal**: phone place searches use the user's current position.
**Independent test**: quickstart.md step 2.

- [x] T006 [P] [US1] Write a failing test in core/src/tools.rs: `cari_tempat` with a host whose `location()` returns a
  fix builds the ~5 km box; with none it searches the query as said (no town appended)
- [x] T007 [US1] Change `cari_tempat` in core/src/tools.rs per T006
- [x] T008 [P] [US1] Add hidden `LocationTool` (`lokasi_sekarang`, contracts/lokasi_sekarang.md) in
  app/lib/features/assistant/phone_tools/tools/location_tool.dart; let `PhoneTool` mark a tool hidden and keep hidden
  tools out of `PhoneTools.specs` in app/lib/features/assistant/phone_tools/phone_tools.dart; register it in
  `PhoneTools.all`
- [x] T009 [P] [US1] Test in test/features/assistant/location_tool_test.dart: hidden from specs, result format,
  permission-missing error
- [x] T010 [US1] Implement `location()` / `location_cached()` on `PhoneHost` in
  app/native/hub/src/actors/phone/host.rs with a `Place` (T003) whose fetch runs `run_extra("lokasi_sekarang", {})`
  and parses "lat,lon"

## Phase 4: User Story 2 - No location icon all day (P1)

**Goal**: no GPS between requests.
**Independent test**: quickstart.md step 1.

- [x] T011 [US2] Remove `getPositionStream` and `_gps` from app/lib/features/assistant/engine/phone_engine.dart; on
  bridge connect send one fix (via the LocationTool logic) if permission is granted
- [x] T012 [US2] System prompt in core/src/agent.rs reads `host.location_cached()` and the cached town only (never
  `location()`); unknown position → "lokasi tidak diketahui; tanya pengguna areanya kalau perlu"; update the prompt test

## Phase 5: User Story 3 - The glasses still know where I am (P2)

**Goal**: glasses get a fix from the phone on demand.
**Independent test**: quickstart.md step 3.

- [x] T013 [US3] In firmware/src/phone.rs keep pushed fixes with their time; `location()` returns a pushed fix under
  10 min, else (phone connected) `call("lokasi_sekarang", {}, 8 s)` and stores the result; `location_cached()` returns
  the last fix of any age
- [ ] T014 (blocked: firmware build broken since 21 Nov by workspace-hack tokio features; needs cargo-hakari) [US3] Wire `FwHost::location_cached` in firmware/src/engine.rs; build-check the firmware (no flash without
  the board attached)

## Phase 6: User Story 4 - Sora names the right town (P3)

**Goal**: town from the position, never a hardcoded one.
**Independent test**: quickstart.md step 4.

- [x] T015 [US4] Remove `LOKASI=Sukamaju` from app/native/hub/phone.env
- [x] T016 [US4] STT hint in core/src/agent.rs (`hear_command`): wake word plus the configured town only (no hardcoded one)
- [x] T017 [US4] Prompt names the cached town ("sekitar <kota>") in core/src/agent.rs; laptop keeps an optional
  configured town as fallback

## Phase 7: Polish

- [x] T018 Run affected tests: `cargo test -p sora-core --lib`, `cargo test -p hub`, the new Flutter test
- [ ] T019 Rebuild the phone app (Rust changed), run quickstart.md steps 1, 2, 4, 5 on the phone and record results
- [ ] T020 Mark tasks done and commit on `001-location-on-demand`

## Dependencies

Setup → Foundational (T002–T005) → US1 → US2 → US3 → US4 → Polish. US3 needs T008 (the phone tool). US4 needs T003.

## Parallel examples

- US1: T006 (core test) with T008/T009 (Dart tool + test).

## Implementation strategy

MVP = Foundational + US1 (correct nearby results on the phone); then US2 removes the stream; US3 restores glasses
support; US4 cleans up the town name.
