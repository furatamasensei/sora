// Sora on a computer: a stub until desktop parity lands (specs/035-drop-rust US4). It keeps the engine seam and the
// computer's own bits of UI compiling, with no native core behind it.
import 'dart:typed_data';

import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/features/settings/data/settings_sync_repository.dart';

import 'engine_texts.dart';

class DesktopEngine extends Engine {
  DesktopEngine({required SettingsSyncRepository settings})
    : _settings = settings {
    _show();
  }

  final SettingsSyncRepository _settings;
  bool _started = false;

  /// Nothing listens yet on a computer (US4); the idle view keeps every page drawing.
  void _show() => publish(
    SoraView(
      listen: 'idle',
      heard: '',
      heardId: 0,
      speakLevel: 0,
      micLevel: 0,
      userVoice: false,
      enrollStep: 0,
      enrollTotal: 0,
      enrollLine: '',
      aiMissing: const [],
      aiHint: '',
      activity: '',
      reply: '',
      voice: -1,
      wake: '',
      providers: '',
      hasTts: false,
      speak: false,
      log: const [],
      notice: '',
      signedOut: false,
    ),
  );

  @override
  List<DeviceStatus> get devices => [
    // This app is the computer, so it's online whenever it's drawing.
    DeviceStatus(
      icon: TablerIcons.deviceDesktop,
      label: engineTexts.shellDeviceComputer,
      on: true,
    ),
  ];

  @override
  List<Capability> get capabilities => const [];

  @override
  Future<void> refreshPermissions() async {}

  @override
  Future<void> grant(String name) async {}

  @override
  Future<void> start(String session) async {
    if (_started) return;
    _started = true;
    notifyListeners();
  }

  @override
  bool get started => _started;

  @override
  void session(String token) {}

  @override
  String get blocked => '';

  @override
  String get voiceBlocked => '';

  /// The mic Sora listens on hears nothing (US4); nothing to offer yet.
  ({String dead, String offer})? get micOffer => null;

  void useMic(String name) {}
  void keepMic() {}

  /// Re-reads the computer's `.env` (US4).
  void reloadEnv() {}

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

  @override
  List<SettingsSection> get extraSettings => const [];
}
