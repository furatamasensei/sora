# Phone voice through music and noise Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Music and steady noise neither open nor hold open a phone utterance, and non-voice utterances never reach STT.

**Architecture:** `core::vad::Vad` accepts an optional per-frame speech probability; the phone loop feeds it RNNoise's
probability (`sora_host::denoise::Denoiser`) in 20 ms slices and drops utterances under 35 % voice share before STT.
Audio sent to STT stays raw.

**Tech Stack:** Rust, nnnoiseless (already a sora-host dependency).

**Spec:** `docs/superpowers/specs/2026-12-04-phone-voice-noise-design.md`

## Global Constraints
- Raw (not denoised) samples go to the VAD buffer, the voiceprint and STT.
- Voice share threshold 0.35 (the desktop's `MIN_VOICE_SHARE`); speech probability threshold 0.5.
- Without a probability the VAD behaves exactly as today (desktop and existing tests unchanged).

## Review Focus
- Owner talking over music: the loudness floor rises with the music; with a probability the loudness bar drops to
  1.5x the floor (min 1200) so the owner is still heard. Test `voice_gate_hears_speech_over_loud_floor`.
- Loud steady noise with low probability: no utterance opens. Test `voice_gate_ignores_loud_non_voice`.
- Enrollment takes are not gated (recorded in quiet, on purpose).
- A probability set once keeps applying until changed (the phone sets it per slice).

---

### Task 1: speech-probability gate in the VAD

**Files:** Modify `core/src/vad.rs`

**Interfaces:** Produces `Vad::set_voice(&mut self, p: f32)`; field `voice: Option<f32>`.

- [ ] Tests in `core/src/vad.rs` tests module:
  - `voice_gate_ignores_loud_non_voice`: `set_voice(0.1)`, push 1 s noise then 3 s `tone` → no utterance, `!speaking()`.
  - `voice_gate_hears_speech_over_loud_floor`: `set_voice(0.1)`, push 6 s of `tone` scaled to 3000 RMS (floor rises),
    then `set_voice(0.9)` and push 1 s of tone at 6000 RMS → `speaking()`.
- [ ] Implement: in `on_frame`, with `Some(p)` → `voiced = p > 0.5 && rms > (noise * 1.5).max(1200.0)`; `None` → today's rule.
- [ ] `cargo test -p sora-core --lib vad::` passes; commit `feat(core): vad takes an optional speech probability`.

### Task 2: phone loop feeds the probability and drops non-voice

**Files:** Modify `app/native/hub/src/actors/phone/mod.rs`

**Interfaces:** Consumes `Vad::set_voice`, `sora_host::denoise::{Denoiser, voice_share}`.

- [ ] A `Denoiser` lives beside `vad` (reset with it). `vad.push(&chunk)` becomes: for each 320-sample slice of the
      chunk, `den.push(slice)`, `vad.set_voice(den.voice)`, collect `vad.push(slice)`.
- [ ] In the utterance loop, after the enrollment branch and before the LAN claim: `voice_share(&u.pcm) < 0.35` →
      log `🔇 diabaikan: bukan suara orang ({share}% suara)` and `continue`.
- [ ] `cargo check -p hub`; commit `feat(hub): phone voice mode ignores music and noise`.
