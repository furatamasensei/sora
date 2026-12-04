// Sora on a computer: the Rust hub (native/hub/src/desktop.rs) is the brain; this engine turns its `UiView`
// into the shared `SoraView` and adds the computer's own settings sections.
import 'dart:async';
import 'dart:io' show Platform, Process;
import 'dart:typed_data';

import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/features/auth/data/session_token.dart';
import 'package:sora/features/settings/data/settings_sync_repository.dart';
import 'package:sora/features/desktop/view/desktop_settings.dart';
import 'package:sora/src/bindings/bindings.dart';

import 'engine_texts.dart';
import 'sora_view_native.dart';

/// A computer's capabilities from the hub's enumeration; no OS permission dialogs here (macOS asks by itself the
/// first time the mic or camera opens).
List<Capability> desktopCapabilities(UiView? v) => [
  capability('Mikrofon', present: v?.mics.isNotEmpty ?? false),
  capability('Speaker', present: v?.speakers.isNotEmpty ?? false),
];

/// Why this computer can't record the owner's voice now ('' = it can).
String desktopVoiceBlocker(UiView? v) => v == null
    ? engineTexts.engineDesktopNotReady
    : v.mics.isEmpty
    ? engineTexts.engineDesktopNoMic
    : v.aiMissing.isNotEmpty
    ? engineTexts.engineDesktopAiMissingVoice(v.aiMissing.join(', '), v.envPath)
    : '';

/// [n] differs from the last snapshot [o] only in its audio levels (the voice flag `userVoice` aside).
bool desktopLevelsOnly(UiView n, UiView? o) =>
    o != null &&
    (n.micVoice > 0.5) == (o.micVoice > 0.5) &&
    n.copyWith(micLevel: o.micLevel, micVoice: o.micVoice, micRms: o.micRms, wave: o.wave, speakLevel: o.speakLevel) == o;

class DesktopEngine extends Engine {
  final SettingsSyncRepository _settings;

  DesktopEngine({required this._settings}) {
    _subs.add(
      UiView.rustSignalStream.listen((p) {
        final n = p.message, o = raw;
        raw = n;
        publish(soraViewFromDesktop(n), levelsOnly: desktopLevelsOnly(n, o));
      }),
    );
    _subs.add(VoiceprintSaved.rustSignalStream.listen((p) => _settings.push({'voiceprint': p.message.json})));
    _subs.add(PhotoBlob.rustSignalStream.listen((p) => photos[p.message.id] = p.binary));
  }

  final _subs = <StreamSubscription>[];

  /// The hub's whole snapshot, for the computer's own settings sections.
  UiView? raw;
  bool _started = false;

  /// Chat photos by id (the hub sends each once).
  final photos = <int, Uint8List>{};

  @override
  List<DeviceStatus> get devices => [
    // This app is the computer, so it's online whenever it's drawing.
    DeviceStatus(icon: TablerIcons.deviceDesktop, label: engineTexts.shellDeviceComputer, on: true),
  ];

  @override
  List<Capability> get capabilities => desktopCapabilities(raw);

  @override
  Future<void> refreshPermissions() async {}

  /// The only permission a computer can lack is macOS's microphone: its System Settings pane grants it.
  @override
  Future<void> grant(String name) async {
    if (capabilityKey(name) == 'Mikrofon' && Platform.isMacOS) {
      await Process.run('open', ['x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone']);
    }
  }

  /// The hub runs from app start (rinf's main); signing in only hands it the session as the providers' key.
  @override
  Future<void> start(String session) async {
    this.session(session);
    if (_started) return;
    _started = true;
    notifyListeners();
  }

  @override
  bool get started => _started;

  @override
  void session(String token) => UiCommandSession(keys: sessionEnv(token)).sendSignalToRust();

  @override
  String get voiceBlocked => desktopVoiceBlocker(raw);

  @override
  String get blocked => raw != null && raw!.mics.isEmpty ? engineTexts.engineDesktopBlocked : '';

  /// The mic Sora listens on hears nothing at all (an empty jack), and an input that does hear the room; null when
  /// fine. Never swapped without asking: a silent mic may be muted on purpose.
  ({String dead, String offer})? get micOffer {
    final v = raw;
    return v == null || v.micOffer.isEmpty ? null : (dead: v.micDead, offer: v.micOffer);
  }

  void useMic(String name) => UiCommandUseMic(name: name).sendSignalToRust();
  void keepMic() => UiCommandKeepMic().sendSignalToRust();

  @override
  void startEnroll() => UiCommandStartEnroll().sendSignalToRust();
  @override
  void forgetVoice() => UiCommandForgetVoice().sendSignalToRust();
  @override
  void setThreshold(double v) => UiCommandSetThreshold(value: v).sendSignalToRust();
  @override
  void setSpeak(bool on) {
    UiCommandSetSpeak(on: on).sendSignalToRust();
    _settings.push({'speak': on});
  }

  @override
  void setVoiceprint(String json) => UiCommandSetVoiceprint(json: json).sendSignalToRust();
  @override
  void play(Uint8List pcm) => PhonePlay().sendSignalToRust(pcm);
  @override
  void clearNotice() => UiCommandClearNotice().sendSignalToRust();

  @override
  List<SettingsSection> get extraSettings => [
    SettingsSection(engineTexts.engineSectionAssistant, (c) => AssistantSection(this)),
  ];

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}
