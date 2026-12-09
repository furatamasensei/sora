# Tasks: Hands-Free Always-On Local Wake Word

- [x] Copy `hai_sora.onnx` to `app/assets/models/hai_sora.onnx`
- [ ] Update `wake.dart` (`OrtSessionOptions`, `reset()`, `close()`)
- [ ] Update `voice_loop.dart` (remove `_hearWake`, add `handsFree` + `WakeDetector` pipeline, idle STT guard)
- [ ] Update `sora_view.dart`, `sora_view_native.dart`, `engine.dart`, `web_engine.dart`, `phone_engine.dart`, `desktop_engine.dart`, `services_io.dart`, `app_cubit.dart`
- [ ] Add Windows hide-to-tray & system tray menu in `desktop_chrome.dart`
- [ ] Add l10n keys to `app_{en,id,ja,pt}.arb`, run `flutter gen-l10n`, and add Settings toggle in `settings_page.dart`
- [ ] Update/add unit tests and run `flutter analyze` + affected `flutter test`
