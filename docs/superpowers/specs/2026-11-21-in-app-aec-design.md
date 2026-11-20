# In-app echo cancelling (no PipeWire config)

## Why
Barge-in on the laptop (#13) needed `host/linux/echo-cancel.conf`: a PipeWire module that adds an
"Echo-Cancel Source" to the user's sound menu and becomes their default mic. Installing it changes the
user's computer; the app must not. The app plays Sora's reply itself, so it has the echo reference and can
cancel in-process, on every OS, and later on the phone.

## Goals / non-goals
- Goal: same barge-in as #13 (any speech cuts the reply on the laptop mic) with no system audio changes.
- Non-goal: the phone (next step, reuses this module). No NS/AGC from WebRTC (they hurt the voiceprint).
- Anti-goal: anything that touches the user's audio graph, default devices or volumes.

## Approaches
- **sonora (picked):** pure-Rust port of WebRTC APM (AEC3), the same canceller PipeWire uses. No C++ build,
  cross-compiles to Android.
- webrtc-audio-processing crate: same algorithm, but a heavy C++ build on this 8 GB laptop and painful for Android.
- PipeWire module loaded at runtime: still edits the user's audio graph, Linux only.

Measured on this laptop (raw mic, Sora clip on the speaker, owner speaking twice mid-reply):

| | sonora | PipeWire |
|---|---|---|
| Silero > 0.5 on echo only | 0–1% | 0–3% |
| Silero > 0.5 on owner speech | 51–52% | 50% |
| owner voiceprint (threshold 0.44) | 0.61 / 0.42 | 0.46 / 0.30 |

## Design
- `host/src/aec.rs`: sonora `AudioProcessing`, AEC only (high-pass off), 16 kHz mono, 10 ms frames.
- Reference: the `audio::Output` callback pushes every sample it hands the device (resampled to 16 kHz)
  into a shared FIFO (capped). The mic thread, per 10 ms frame, feeds that much reference (zeros when
  nothing plays) then the mic frame. AEC runs after resampling, before `Agc`.
- `hub.rs`: the laptop mic is always echo-cancelled, so `trusted(ear)` = laptop ear. `aec` field and
  `aec_default_source` (wpctl) removed; `host/linux/echo-cancel.conf` deleted.
- This laptop: remove the installed PipeWire config and set the default mic back to the built-in one.

## Left to the builder
FIFO cap size; handling two outputs at once (clip + reply) as a documented shortcut.
