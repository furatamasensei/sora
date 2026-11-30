# Phone barge-in (in-app echo cancelling on Android)

## Why
The owner can interrupt Sora on the laptop (#13, #14). On the phone, Sora cannot be interrupted: the
mic isn't read while it answers and `PhoneHost::cancelled()` is always false. Same goal as the laptop:
any speech over the reply cuts it and becomes the next command.

## Goals / non-goals / anti-goals
- Goal: barge-in on the phone's own mic + speaker, no Android audio settings changed.
- Non-goal: the glasses' mic; on-device Silero (the phone keeps `sora_core::vad::Vad`).
- Anti-goal: Sora cutting itself off on its own reply.

## Approaches
- **Shared in-app AEC (picked):** move `host/src/aec.rs` (sonora AEC3) to `sora-core` behind an `aec`
  feature; the phone feeds it like the laptop. Proven on the laptop (#14).
- Android VOICE_COMMUNICATION preset: platform AEC + forced NS/AGC (NS/AGC hurt the voiceprint on the
  laptop, 0.63 → 0.38), varies by phone.
- `AcousticEchoCanceler` via JNI: AEC only, but per-device quality and Java plumbing.

## Design
- `sora_core::aec` (feature `aec`): the module from #14, unchanged; host uses it from core.
- Phone speaker: one AAudio output stream kept open, data callback mixes every sound's queue (reply,
  chime, onboarding clip), hands the mix to `aec::push_render`, and sets the orb level (lesson of #14:
  a stream per sound shifts the echo delay and the canceller starts over).
- Phone mic: `Mic::read` runs the canceller. While `handle` runs, a watcher thread reads the mic with its
  own `Vad`; speech ≥ 0.6 s while the reply is audible sets the cancel flag (`cancelled()`), and the
  cut-in utterance is the next command (no wake, no voiceprint), as on the laptop.

## Left to the builder
Watcher timeout after the cut (8 s, `LISTEN_FOR`); live numbers on the phone decide the 0.6 s.
