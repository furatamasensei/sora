// Sora on a computer: a stub until desktop parity lands (specs/035-drop-rust US4). It keeps the engine seam and the
// computer's own bits of UI compiling, with no native core behind it.
import 'dart:async';
import 'dart:typed_data';

import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import 'package:sora/core/network/api_client.dart';
import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/features/chat/data/chat_transport_server.dart' show speakAloud, voiceMode;
import 'package:sora/features/settings/data/settings_sync_repository.dart';

import 'engine_texts.dart';
import 'sora_view_native.dart';
import 'voice_loop.dart';

class DesktopEngine extends Engine {
  DesktopEngine({required SettingsSyncRepository settings, ApiClient? api, bool wakeWord = true})
    : _settings = settings { // ignore: prefer_initializing_formals
    if (api != null) {
      _loop = VoiceLoop(
        api: api,
        onVoiceprint: (json) => _settings.push({'voiceprint': json}),
        language: () => engineTexts.localeName,
        onWake: ({required bool front}) async {
          if (front) {
            final open = openChat;
            if (open != null && !open()) return false;
          }
          return true;
        },
      )..addListener(_changed);
      if (!wakeWord) _loop!.setHandsFree(false);
      voiceMode = _loop!.voiceMode;
      speakAloud = _loop!.speakText;
    }
    _show();
  }

  final SettingsSyncRepository _settings;
  VoiceLoop? _loop;
  VoiceView? _raw;
  bool _started = false;

  void _changed() {
    final loop = _loop;
    if (loop == null) return;
    final n = loop.view, o = _raw;
    final levelsOnly = o != null && n.copyWith(micLevel: o.micLevel, speakLevel: o.speakLevel) == o;
    _raw = n;
    publish(soraViewFromVoice(n), levelsOnly: levelsOnly);
  }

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
    await _loop?.start();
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
  void startEnroll() => _loop?.startEnroll();
  @override
  void forgetVoice() => _loop?.forgetVoice();
  @override
  void setThreshold(double v) => _loop?.setThreshold(v);
  @override
  void setSpeak(bool on) {
    _loop?.setSpeak(on);
    _settings.push({'speak': on});
  }

  @override
  void setHandsFree(bool on) {
    _loop?.setHandsFree(on);
    _settings.push({'hands_free': on});
  }

  @override
  void setVoiceprint(String json) => _loop?.setVoiceprint(json);
  @override
  void play(Uint8List pcm) {
    final loop = _loop;
    if (loop != null) unawaited(loop.play(pcm));
  }
  @override
  void clearNotice() {}

  @override
  List<SettingsSection> get extraSettings => const [];

  @override
  void dispose() {
    _loop?.dispose();
    super.dispose();
  }
}
