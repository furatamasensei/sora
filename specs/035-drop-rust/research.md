# Research: 035 drop Rust

Sources: pub.dev pages (fetched 2026-12-05), sorarin `server/src/http/handlers/chat.rs`, `services/agent.rs`.

## Brain on the server
- Decision: extend `POST /chat` (`{text, history, tz}`, SSE events) with `device_tools` + `resume` and a
  `device_call` event; move `core` tools into `services/agent.rs`.
- Rationale: the server already runs the tool loop for web and automations; one copy (constitution IV).
- Alternatives: port `core/agent.rs` to Dart (duplicate loop); WSS/WebRTC (persistent per-user connections, owner
  rejected waiting connections at 10k users).

## ONNX inference — `flutter_onnxruntime` 1.10.0 (ORT 1.28.0)
- Android, Windows, Linux, macOS, web, iOS. Silero state passed as normal inputs/outputs each run.
- Notes: Windows/Linux fetch ORT from a mirror; pin `ONNXRUNTIME_URL`/`ONNXRUNTIME_SHA256`. macOS target ≥ 14.
  Android ProGuard keep `ai.onnxruntime`.
- Rejected: `onnxruntime` 1.4.1 (stale, ~2 years), `fonnx` (model-specific API, macOS arm64 only).

## Mic — `record` 7.2.0 stream mode
- PCM16 16 kHz mono stream on Android/Windows/macOS/Linux. Android: `audioSource: voiceCommunication`,
  `audioManagerMode: modeInCommunication`, `echoCancel/noiseSuppress/autoGain: true`, `useLegacy: false`.
- Covers the Android need: **no custom Kotlin audio channel** (replaces the design's Kotlin plan; smaller).
- Desktop: no OS echo cancel through `record`; Linux needs `parecord`/`pactl`. Desktop AEC is decided in phase 5
  (today: sonora AEC3 in Rust). Phone ships without that dependency.

## Playback — `flutter_soloud` 5.5.1
- Push buffer stream (`setBufferStream`) for TTS and Live 24 kHz PCM; wave data for the speak level.
- Verify in phase 3 that PCM16 feed and stop/flush are available; fallback is a small AudioTrack channel.
- Rejected: `flutter_pcm_sound` (no Windows/Linux), `just_audio` (no PCM push).

## Gemini Live — `web_socket_channel` 3.0.3
- All platforms; `live_web.dart` logic generalised into one client (`live_client.dart`).

## Desktop (phase 5)
- Camera: `camera_desktop` 2.0.0 (Media Foundation / AVFoundation / GStreamer, `takePicture`).
- Screenshot: platform channel (Windows CopyFromScreen as today, macOS ScreenCaptureKit, Linux xdg portal via
  `dbus`); `screen_capturer` is interactive and has no Wayland support.

## Fbank (voiceprint features)
- Port `core/voice.rs` fbank to Dart (`fbank.dart`): one FFT per 10 ms frame, ~2 s clips; Dart is fast enough.
