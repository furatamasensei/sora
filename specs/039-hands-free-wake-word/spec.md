# Feature Specification: Hands-Free Always-On Local Wake Word

**Feature Branch**: `039-hands-free-wake-word`
**Created**: 2026-12-09
**Status**: Approved

## User Scenarios & Testing

### User Story 1 - Remove Redundant STT Wake Check (Priority: P1)
Card mode (power button 0.5s) and voice mode already open `awake` directly; idle utterances should never be sent to cloud STT just to check for the wake word.

### User Story 2 - Hands-Free Always-On Local ONNX Wake Word (Priority: P1)
When hands-free mode is enabled, Android and Windows continuously score microphone audio locally with `WakeDetector` (`melspectrogram.onnx` + `embedding_model.onnx` + `hai_sora.onnx`). Saying "Hai Sora" / "Hey Sora" wakes Sora (`_awakeUntil`), plays the chime, and passes the following command through `_ownerAudio` voiceprint verification before cloud STT.

### User Story 3 - Stay Alive Unless Force-Closed (Priority: P1)
- **Android**: Foreground service (`FlutterForegroundTask`) keeps the microphone alive in the background while hands-free is enabled.
- **Windows**: Clicking the title bar close button (`X`) hides the window to the system tray (`Open Sora` / `Quit Sora`) instead of exiting, keeping the process and wake word alive. Waking Sora while hidden/unfocused surfaces the Dynamic Island pill.

### User Story 4 - Settings Toggle (Priority: P2)
Users can toggle `Hands-free (Hai Sora)` in Settings (`settings_page.dart`), synced via `SettingsSyncRepository` (`hands_free`), requesting microphone permission before enabling.
