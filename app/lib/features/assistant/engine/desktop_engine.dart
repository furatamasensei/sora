// Sora on a computer: the Rust hub (native/hub/src/desktop.rs) is the brain and the USB/WiFi link to the glasses;
// this engine turns its `UiView` into the shared `SoraView` and adds the computer's own settings sections.
import 'dart:async';
import 'dart:io' show Platform, Process;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import 'package:universal_ble/universal_ble.dart' show AvailabilityState, UniversalBle;

import 'package:sora/core/config.dart';
import 'package:sora/features/assistant/engine/glasses_bridge.dart';
import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/features/auth/data/session_token.dart';
import 'package:sora/features/glasses/data/pair_feed.dart';
import 'package:sora/features/settings/data/settings_sync_repository.dart';
import 'package:sora/features/desktop/view/desktop_settings.dart';
import 'package:sora/src/bindings/bindings.dart';

import 'engine_texts.dart';

/// The unpaired glasses for the pairing page, from whichever link hears them: USB (the hub forwards their
/// `Scan`/`PairStatus`) or Bluetooth (the same `Bridge` the phone uses).
class _UsbFeed extends PairFeed {
  _UsbFeed(this.onWatching);

  /// The pairing page opened or closed.
  final void Function(bool on) onWatching;

  @override
  final scan = ValueNotifier<(int, int, Uint8List)?>(null);
  @override
  final pairStatus = ValueNotifier<(String, String)?>(null);

  @override
  void watching(bool on) => onWatching(on);
}

/// A computer's capabilities from the hub's enumeration and the Bluetooth adapter; no OS permission dialogs here
/// (macOS asks by itself the first time the mic or camera opens).
List<Capability> desktopCapabilities(UiView? v, AvailabilityState bt) => [
  capability('Mikrofon', present: v?.mics.isNotEmpty ?? false),
  capability('Speaker', present: v?.speakers.isNotEmpty ?? false),
  capability('Kamera', present: v?.cameras.isNotEmpty ?? false),
  capability(
    'Bluetooth',
    present: bt != AvailabilityState.unsupported,
    on: bt == AvailabilityState.poweredOn,
    granted: bt == AvailabilityState.unauthorized ? false : null,
  ),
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
        if (n.pairSeq != 0 && n.pairSeq != o?.pairSeq) _feed.pairStatus.value = (n.pairState, n.pairText);
        raw = n;
        publish(SoraView.fromDesktop(n), levelsOnly: desktopLevelsOnly(n, o));
      }),
    );
    if (glassesEnabled) {
      _subs.add(
        UniversalBle.availabilityStream.listen((s) {
          _bt = s;
          notifyListeners();
        }),
      );
      unawaited(
        UniversalBle.getBluetoothAvailabilityState().then((s) {
          _bt = s;
          notifyListeners();
        }, onError: (_) {}),
      );
    }
    _subs.add(VoiceprintSaved.rustSignalStream.listen((p) => _settings.push({'voiceprint': p.message.json})));
    _subs.add(PhotoBlob.rustSignalStream.listen((p) => photos[p.message.id] = p.binary));
    _subs.add(ScanBlob.rustSignalStream.listen((p) => _feed.scan.value = (p.message.w, p.message.h, p.binary)));
  }

  final _subs = <StreamSubscription>[];
  late final _feed = _UsbFeed(_pairingOpen);

  /// The Bluetooth companion link, like the phone's (no tools to lend: this computer is its own brain).
  Bridge? _bridge;
  String _btStatus = '';
  AvailabilityState _bt = AvailabilityState.unknown;

  /// The hub's whole snapshot, for the computer's own settings sections.
  UiView? raw;
  bool _started = false;

  /// Chat photos by id (the hub sends each once).
  final photos = <int, Uint8List>{};

  @override
  List<DeviceStatus> get devices {
    final v = raw;
    return [
      DeviceStatus(icon: TablerIcons.deviceMobile, label: engineTexts.shellDevicePhone, on: v?.phoneLinked ?? false),
      // This app is the computer, so it's online whenever it's drawing.
      DeviceStatus(icon: TablerIcons.deviceDesktop, label: engineTexts.shellDeviceComputer, on: true),
      if (glassesEnabled)
        DeviceStatus(
          icon: TablerIcons.eyeglass,
          label: engineTexts.shellDeviceGlasses,
          on: v?.linkState == 'ok' || (_bridge?.connected ?? false),
          detail: v?.presenceRssi != null
              ? '${v!.presenceRssi!.round()} dBm'
              : _btStatus.isEmpty
              ? null
              : _btStatus,
        ),
    ];
  }

  @override
  PairFeed? get pairFeed => _feed;

  @override
  List<Capability> get capabilities => withoutGlasses(desktopCapabilities(raw, _bt));

  @override
  Future<void> refreshPermissions() async {}

  /// The only permission a computer can lack is macOS's Bluetooth: its System Settings pane grants it.
  @override
  Future<void> grant(String name) async {
    if (capabilityKey(name) == 'Bluetooth' && Platform.isMacOS) {
      await Process.run('open', ['x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth']);
    }
  }

  /// The hub runs from app start (rinf's main); signing in only hands it the session as the providers' key.
  @override
  Future<void> start(String session) async {
    this.session(session);
    if (_started) return;
    _started = true;
    notifyListeners();
    if (!glassesEnabled) return;
    final b = Bridge(
      deviceName: 'Komputer', // native/hub/src/desktop.rs keeps the HP icon off for this name
      tools: const [],
      run: (name, _) async => throw 'komputer tidak meminjamkan tool lewat Bluetooth', // l10n-ignore: error text for the AI tool channel
      log: (_) {},
    );
    _bridge = b;
    _subs.add(
      b.status.stream.listen((s) {
        _btStatus = s;
        notifyListeners();
      }),
    );
    // both links feed the one pairing view; a frame from either is the camera's
    b.scan.addListener(() => _feed.scan.value = b.scan.value ?? _feed.scan.value);
    b.pairStatus.addListener(() => _feed.pairStatus.value = b.pairStatus.value ?? _feed.pairStatus.value);
  }

  /// The glasses take one Bluetooth companion; this computer lends them nothing over it (no tools, no voice check),
  /// so it holds that slot only while the pairing page is open, never taking it from the phone otherwise.
  void _pairingOpen(bool on) {
    final b = _bridge;
    if (b == null) return;
    if (on) {
      // waits out a missing or switched-off adapter by itself (says so in its status) and connects once on
      unawaited(b.start());
    } else {
      unawaited(b.stop());
      _btStatus = '';
      notifyListeners();
    }
  }

  @override
  bool get started => _started;

  @override
  void session(String token) => UiCommandSession(keys: sessionEnv(token)).sendSignalToRust();

  @override
  String get linkText =>
      [if (raw != null) 'USB/WiFi: ${raw!.linkText}', if (_btStatus.isNotEmpty) 'Bluetooth: $_btStatus'].join('\n');

  @override
  String get voiceBlocked => desktopVoiceBlocker(raw);

  @override
  String get blocked => raw != null && raw!.mics.isEmpty ? engineTexts.engineDesktopBlocked : '';

  @override
  bool get glassesListening => false;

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
    if (glassesEnabled) SettingsSection(engineTexts.engineSectionUsb, (c) => UsbSection(this)),
    SettingsSection(engineTexts.engineSectionAssistant, (c) => AssistantSection(this)),
    if (glassesEnabled) SettingsSection(engineTexts.engineSectionWifi, (c) => WifiSection(this)),
    if (glassesEnabled) SettingsSection(engineTexts.engineSectionBle, (c) => BleSection(this)),
  ];

  @override
  void dispose() {
    unawaited(_bridge?.stop());
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}
