import 'package:record/record.dart';

import 'package:sora/features/assistant/engine/desktop_engine.dart';
import 'package:sora/features/assistant/engine/engine.dart';

/// Sora in a browser tab: the computer's engine (the same voice loop as every device), opened by the chat's voice
/// button only: no wake word and no devices. Her brain runs on the server, as everywhere.
class WebEngine extends DesktopEngine {
  WebEngine({required super.settings, required super.api}) : super(wakeWord: false);

  /// Nothing is displayed on a page: there is no phone and no computer behind it.
  @override
  List<DeviceStatus> get devices => const [];

  /// Voice mode needs the microphone: the browser's own prompt.
  @override
  Future<bool> ensureMic() async {
    final recorder = AudioRecorder();
    try {
      return await recorder.hasPermission();
    } catch (_) {
      return false; // no microphone at all
    } finally {
      await recorder.dispose();
    }
  }

  /// A tab never waits for the wake word, whatever the account's other devices do.
  @override
  void setHandsFree(bool on) {}
}
