import 'dart:typed_data';

import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/features/glasses/data/pair_feed.dart';
import 'package:sora/features/settings/data/settings_sync_repository.dart';

/// Sora in a browser tab: no voice, no wake word and no devices, and her brain runs on the server (the chat's
/// transport posts the turn, see `features/chat/data/chat_transport_web.dart`). The page reads the same engine as
/// every other platform, so it draws the same screens.
class WebEngine extends Engine {
  WebEngine({required SettingsSyncRepository settings}) : _settings = settings {
    // the orb idles from the first frame: nothing loads, nothing shifts
    publish(
      const SoraView(
        listen: 'idle',
        heard: '',
        heardId: 0,
        speakLevel: 0,
        micLevel: 0,
        userVoice: false,
        ear: false,
        enrollStep: 0,
        enrollTotal: 0,
        enrollLine: '',
        aiMissing: [],
        aiHint: '',
        activity: '',
        reply: '',
        voice: -1,
        wake: '',
        providers: '',
        hasTts: false,
        speak: false,
        log: [],
        notice: '',
        signedOut: false,
      ),
    );
  }

  final SettingsSyncRepository _settings;
  bool _started = false;

  /// Nothing is displayed on a page: there is no phone, no computer and no glasses behind it.
  @override
  List<DeviceStatus> get devices => const [];

  @override
  PairFeed? get pairFeed => null;

  /// A browser asks for no permission: there is no mic, no Bluetooth and no notifications to grant.
  @override
  List<Capability> get capabilities => const [];

  @override
  Future<void> refreshPermissions() async {}

  @override
  Future<void> grant(String name) async {}

  @override
  String get blocked => '';

  @override
  String get voiceBlocked => '';

  @override
  bool get glassesListening => false;

  /// Nothing to start but the session the chat calls with.
  @override
  Future<void> start(String session) async {
    _started = true;
    notifyListeners();
  }

  @override
  bool get started => _started;

  @override
  void session(String token) {
    // the session reaches the server through ApiClient, which reads it from the same store
    notifyListeners();
  }

  /// The settings page's "Kacamata" line, which never shows (the glasses are hidden in a browser).
  @override
  String get linkText => '';

  @override
  void startEnroll() {}

  @override
  void forgetVoice() {}

  @override
  void setThreshold(double v) {}

  @override
  void setSpeak(bool on) => _settings.push({'speak': on});

  @override
  void setVoiceprint(String json) {}

  @override
  void play(Uint8List pcm) {}

  @override
  void clearNotice() {}

  /// The computer's own settings sections (the hub, the board) have nothing to show in a browser.
  @override
  List<SettingsSection> get extraSettings => const [];
}