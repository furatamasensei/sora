# Implementation Plan: Hands-Free Always-On Local Wake Word

## Constitution Check
- **I. Evidence Before Conclusions**: Verified `hai_sora.onnx` (205,430 bytes, valid PyTorch ONNX) and `nativeapi` tray/menu APIs before coding.
- **II. Smallest Complete Change**: Reuse `WakeDetector` (`wake.dart`), `VoiceLoop` (`voice_loop.dart`), `SettingsSyncRepository`, and `nativeapi` `TrayIcon`/`Menu`.
- **III. Owner's Privacy**: Always-on mic is opt-in (`hands_free`). No audio leaves the device to cloud STT while idle (`!awake`); commands after wake still pass `_ownerAudio` voiceprint verification.
- **IV. One Codebase, Every Device**: Both `PhoneEngine` (Android) and `DesktopEngine` (Windows) share `VoiceLoop`.
- **V. Plain Indonesian for Users**: All user-facing strings localized in `app_{en,id,ja,pt}.arb`.

## Verification Plan
- `flutter gen-l10n`
- `flutter analyze` on all modified Dart files
- `flutter test` on affected tests (`voice_loop_test.dart` and any affected engine/settings tests)
- `git diff --check`
