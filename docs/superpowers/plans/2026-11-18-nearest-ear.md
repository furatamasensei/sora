# Nearest Ear Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Sora keeps hearing the user wherever they are: every device with a mic (glasses, laptop, phone) is an ear; one utterance heard by several ears is answered once, by the clearest ear.

**Architecture:** Phase 1 (this plan, done first): the laptop hub gets its own mic as a second ear next to the glasses' mic; a small arbiter (`host/src/ears.rs`) holds an utterance up to 300 ms when another ear is still mid-speech and keeps the clearest one (speech RMS / that ear's noise floor). Phase 2: the Android app runs `sora-core` on the phone mic (ear + brain when the laptop is out of reach). Phase 3: devices that can't reach the laptop announce "aku jawab" with their score over BLE/LAN; highest score answers.

**Tech Stack:** Rust (`sora-host`, `sora-core`), `arecord` subprocess for the laptop mic (same pattern as the existing `aplay` output).

**Spec:** conversation of 2026-11-18 (nearest-ear design, latency notes: hold ≤300 ms only while another ear is still speaking; otherwise dispatch immediately).

## Global Constraints

- Arbitration window: 300 ms, and only when the other ear is still speaking.
- Ties: glasses beat laptop (mic closest to the mouth).
- Glasses away (passive): their audio is still ignored; the laptop ear keeps working.
- No new crates; laptop mic via `arecord -q -t raw -f S16_LE -r 16000 -c 1`.

## Review Focus

- `arecord` missing or no input device → hub keeps working with the glasses only, logs once.
- Sora's own reply heard by the laptop mic → existing echo gate (`last_spoken`) must cover every ear.
- Only one ear hears → no added latency.
- Both ears hear, VAD ends at different moments → answered once.
- Same ear produces two utterances inside the window → both kept, in order.

---

### Task 1: Arbiter

**Files:** Create `host/src/ears.rs`; modify `host/src/lib.rs`; `core/src/vad.rs` (add `pub fn noise(&self) -> f32`).

**Interfaces — Produces:**
- `pub const GLASSES: usize = 0; pub const LAPTOP: usize = 1; pub const WINDOW: Duration` (300 ms)
- `pub fn clarity(pcm: &[i16], noise: f32) -> f32`
- `Pick::offer(&mut self, ear: usize, u: Utterance, score: f32, other_speaking: bool, now: Instant) -> Vec<(usize, Utterance)>`
- `Pick::expire(&mut self, now: Instant) -> Option<(usize, Utterance)>`

- [ ] Tests: `alone_goes_straight_through`, `clearer_ear_wins`, `held_until_window_ends`, `tie_goes_to_glasses`, `same_ear_twice_keeps_both`.
- [ ] Implement, `cargo test -p sora-host ears` passes.

### Task 2: Laptop mic + hub wiring

**Files:** Create `host/src/mic.rs` (`pub fn spawn(notify: Notify) -> Result<Receiver<Vec<i16>>, String>`); modify `host/src/hub.rs` (one `Vad` per ear, `on_audio(ear, samples)`, `Pick` in `poll`, echo gate and barge-in on any ear).

- [ ] `cargo test -p sora-host` passes; app run: log shows `🎙 mic laptop aktif`, wake word answered with the glasses away.

### Task 3 (Phase 2): phone ear + brain — separate plan.

### Task 4 (Phase 3): cross-device claim — separate plan.
