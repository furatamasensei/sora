# Phone Barge-in Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans. Steps use `- [ ]`.

**Goal:** Interrupt Sora on the phone by speaking over its reply.
**Architecture:** sonora AEC shared in `sora-core`; one AAudio output stream mixing all sounds feeds the reference; a mic watcher during `handle` sets the cancel flag.
**Tech Stack:** Rust, ndk 0.9 AAudio, sonora 0.3, rinf.
**Spec:** `docs/superpowers/specs/2026-11-21-phone-barge-in-design.md`

## Global Constraints
- No Android audio settings changed. AEC only (no NS/AGC/HPF).
- No `flutter install`; Android via `flutter run -d <phone>` (arm64 only, see AGENTS.md) or `adb install -r` (keeps data).

## Review Focus
- Reply cancelled mid-TTS: queued sound cut at once (sink drop clears its queue).
- Onboarding `PhonePlay` clips still stop when a newer one starts.
- App off screen: mic closed as before; output stream may stay open (it holds no mic).

---

### Task 1: `aec` into sora-core
**Files:** move `host/src/aec.rs` → `core/src/aec.rs`; `core/Cargo.toml` feature `aec = ["dep:sonora"]`; `core/src/lib.rs`; `host/Cargo.toml` (`sora-core` features + drop `sonora`), `host/src/lib.rs`, `host/src/audio.rs` (`sora_core::aec`); `app/native/hub/Cargo.toml` android `sora-core` features + `aec`.
- [ ] `cargo test -p sora-core --features aec aec::` → 3 passed; `cargo test -p sora-host --lib` → 47 passed. Commit.

### Task 2: phone speaker = one mixed AAudio stream
**Files:** `app/native/hub/src/phone.rs` (`mod audio`).
**Interfaces:** `audio::Out: Speaker` unchanged for callers; `fn mix(outs: &mut Vec<Arc<Queue>>, frames) -> Vec<i16>` pure.
- [ ] Test `mix_sums_and_drops_closed` (host-run unit test of the pure fn) RED → implement → GREEN.
- [ ] `cargo check --target aarch64-linux-android -p hub`. Commit.

### Task 3: AEC on the mic + barge watcher
**Files:** `phone.rs` (`Mic` holds `sora_core::aec::Aec`; `CANCEL` flag; watcher in `handle`; cut-in as next command).
- [ ] Test `barge_needs_audible_reply_and_600ms` on the pure decision fn RED → GREEN.
- [ ] `cargo check` android. Commit.

### Task 4: live on the phone
- [ ] `flutter run -d <phone>` + hot reload, logcat: AEC diag + a full reply with no self-cut + one interruption answered. PR.
