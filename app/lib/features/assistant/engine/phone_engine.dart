// Sora on a phone: Rust (native/hub/src/phone.rs) is the ear and brain while the phone is away from the glasses;
// this engine draws from its `PhoneView`, keeps the Bluetooth link to the glasses (bridge.dart), lends them the
// phone's tools, runs the voice check for them, and owns Android's permissions and foreground service.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:material_ui/material_ui.dart';
import 'package:notification_listener_service/notification_listener_service.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import 'package:universal_ble/universal_ble.dart' show AvailabilityState, UniversalBle;

import 'package:sora/core/config.dart';
import 'package:sora/features/assistant/engine/glasses_bridge.dart';
import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/features/glasses/data/pair_feed.dart';
import 'package:sora/features/settings/data/settings_sync_repository.dart';
import 'package:sora/features/auth/data/session_token.dart';
import 'package:sora/features/calendar/data/calendar_repository.dart';
import 'package:sora/src/bindings/bindings.dart';
import 'package:sora/features/assistant/phone_tools/phone_tools.dart';
import 'package:sora/features/assistant/phone_tools/tools/location_tool.dart';

import 'assist_bridge.dart';

/// A phone's capabilities: its permissions, plus whether Bluetooth is switched on once it may be used.
List<Capability> phoneCapabilities(Map<String, bool> perms, AvailabilityState bt) => [
  for (final e in perms.entries)
    e.key == 'Bluetooth'
        ? capability(
            'Bluetooth',
            present: bt != AvailabilityState.unsupported,
            on: bt == AvailabilityState.poweredOn || bt == AvailabilityState.unknown,
            granted: e.value,
          )
        : capability(e.key, granted: e.value),
];

/// [f], with each call starting only after the previous one finished (failed or not); each call keeps its own result.
Future<void> Function(String) oneAtATime(Future<void> Function(String) f) {
  Future<void> last = Future.value();
  return (arg) {
    final next = last.then((_) => f(arg));
    last = next.catchError((Object _) {}); // the failure still reaches this call's caller through `next`
    return next;
  };
}

class PhoneEngine extends Engine {
  PhoneEngine({required this._settings, required this._calendar, required this._tools}) {
    // Off screen the mic closes: held open it switches off "Ok Google" (this phone's DSP can't share it).
    _life = AppLifecycleListener(
      onStateChange: (s) => PhoneCommandFront(on: s == AppLifecycleState.resumed).sendSignalToRust(),
    );
    // the assistant card (Android's assistant gesture) talks to this same Sora
    AssistBridge(this);
    _subs.add(
      PhoneView.rustSignalStream.listen((p) {
        _raw = p.message;
        publish(SoraView.fromPhone(p.message));
      }),
    );
    _subs.add(VoiceprintSaved.rustSignalStream.listen((p) => _settings.push({'voiceprint': p.message.json})));
    _subs.add(
      PhoneToolCall.rustSignalStream.listen((p) async {
        final c = p.message;
        try {
          final text = await _tools.run(c.name, (jsonDecode(c.args) as Map).cast<String, dynamic>());
          PhoneCommandToolResult(id: c.id, ok: true, text: text).sendSignalToRust();
        } catch (e) {
          PhoneCommandToolResult(id: c.id, ok: false, text: '$e').sendSignalToRust();
        }
      }),
    );
  }

  final SettingsSyncRepository _settings;
  final CalendarRepository _calendar;
  final PhoneTools _tools;
  final _subs = <StreamSubscription>[];
  late final AppLifecycleListener _life;
  PhoneView? _raw;
  Bridge? _bridge;
  int _verifyId = 0;
  String _status = 'belum mulai';
  bool _connected = false;
  String? _session;
  final _perms = <String, bool>{};

  @override
  List<DeviceStatus> get devices => [
    // This app is the phone, so it's online whenever it's drawing.
    const DeviceStatus(icon: TablerIcons.deviceMobile, label: 'HP', on: true),
    DeviceStatus(icon: TablerIcons.deviceDesktop, label: 'Komputer', on: _raw?.lanPeers.contains('laptop') ?? false),
    if (glassesEnabled)
      DeviceStatus(icon: TablerIcons.eyeglass, label: 'Kacamata', on: _connected, detail: _status),
  ];

  @override
  PairFeed? get pairFeed => _bridge;

  AvailabilityState _bt = AvailabilityState.unknown;

  @override
  List<Capability> get capabilities => withoutGlasses(phoneCapabilities(_perms, _bt));

  @override
  Future<void> refreshPermissions() async {
    final p = {
      'Mikrofon': await Permission.microphone.isGranted,
      'Bluetooth': await Permission.bluetoothConnect.isGranted && await Permission.bluetoothScan.isGranted,
      'Lokasi': await Permission.locationWhenInUse.isGranted,
      'Notifikasi app': await Permission.notification.isGranted,
      'Baca notifikasi (pesan)': await NotificationListenerService.isPermissionGranted(),
      'Kontak': await Permission.contacts.isGranted,
      'Telepon': await Permission.phone.isGranted,
      'Kalender': await _calendar.connected(),
      'Tampil di atas app lain': await Permission.systemAlertWindow.isGranted,
    };
    _perms
      ..clear()
      ..addAll(p);
    try {
      _bt = await UniversalBle.getBluetoothAvailabilityState();
    } catch (_) {} // before the Bluetooth permission some phones refuse even this
    notifyListeners();
  }

  // Android's permission_handler refuses a request while another is open (Crashlytics bba63a3e: "Izinkan semua"
  // tapped again mid-loop); every caller (that page, its row buttons, onboarding) goes through this queue.
  late final _grantNext = oneAtATime(_grant);

  @override
  Future<void> grant(String name) => _grantNext(name);

  Future<void> _grant(String name) async {
    switch (name) {
      case 'Mikrofon':
        await Permission.microphone.request();
      case 'Bluetooth':
        await [Permission.bluetoothScan, Permission.bluetoothConnect].request();
      case 'Lokasi':
        await Permission.locationWhenInUse.request();
      case 'Notifikasi app':
        await Permission.notification.request();
      case 'Baca notifikasi (pesan)':
        await NotificationListenerService.requestPermission();
      case 'Kontak':
        await FlutterContacts.permissions.request(PermissionType.read);
      case 'Telepon':
        await Permission.phone.request();
      case 'Kalender':
        await _calendar.connect();
      case 'Tampil di atas app lain':
        // Needed to open Maps / music / the dialer while the phone is in a pocket (background start).
        await FlutterForegroundTask.openSystemAlertWindowSettings();
    }
    await refreshPermissions();
    final s = _session;
    if (s != null && _bridge == null && !holdStart && _perms['Mikrofon'] == true && !_bluetoothMissing) await start(s);
  }

  /// The Bluetooth link to the glasses is all the glasses are for; while they are off sale it is never needed.
  bool get _bluetoothMissing => glassesEnabled && _perms['Bluetooth'] != true;

  /// Foreground service (keeps working with the screen off), the glasses link and Sora's brain. Needs the mic (and
  /// Bluetooth, for the glasses); without them it only remembers the session for when they are granted.
  @override
  Future<void> start(String session) async {
    _session = session;
    if (_bridge != null || _perms['Mikrofon'] != true || _bluetoothMissing) return;
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(channelId: 'sora', channelName: 'Sora tersambung'),
      iosNotificationOptions: const IOSNotificationOptions(),
      foregroundTaskOptions: ForegroundTaskOptions(eventAction: ForegroundTaskEventAction.nothing(), allowWakeLock: true),
    );
    await FlutterForegroundTask.startService(
      serviceTypes: [
        ForegroundServiceTypes.connectedDevice,
        ForegroundServiceTypes.location,
        ForegroundServiceTypes.microphone,
      ],
      notificationTitle: 'Sora',
      notificationText: 'Sora siap',
    );
    final b = Bridge(deviceName: 'HP Android', tools: _tools.specs, run: _tools.run, log: (_) {}, verify: _verify);
    _bridge = b;
    if (glassesEnabled) {
      // Linked to the glasses = they (or the laptop through them) are the brain; otherwise the phone listens.
      b.status.stream.listen((s) {
        // just linked: hand the glasses one fix to start with; later ones they ask for (`lokasi_sekarang`)
        if (b.connected && !_connected) unawaited(_fixToGlasses(b));
        _status = s;
        _connected = b.connected;
        notifyListeners();
        PhoneCommandEar(on: !b.connected).sendSignalToRust();
      });
    }
    notifyListeners();
    PhoneCommandStart(env: sessionEnv(session), tools: jsonEncode(_tools.specs)).sendSignalToRust();
    PhoneCommandEar(on: !b.connected).sendSignalToRust();
    if (glassesEnabled) unawaited(b.start());
  }

  /// One fix for the glasses, no stream: the location icon shows only while it is taken.
  Future<void> _fixToGlasses(Bridge b) async {
    final f = await _tools.tools.whereType<LocationTool>().firstOrNull?.fix();
    if (f != null) await b.sendLocation(f.$1, f.$2);
  }

  @override
  bool get started => _bridge != null;

  @override
  void session(String token) {
    _session = token;
    PhoneCommandSession(token: token).sendSignalToRust();
  }

  /// The glasses' owner check, run by the voice model in Rust.
  Future<(bool, String)> _verify(int frames, String feats, String vp) async {
    final id = ++_verifyId;
    final answer = PhoneVerdict.rustSignalStream.map((p) => p.message).firstWhere((v) => v.id == id);
    PhoneCommandVerifyGlasses(id: id, frames: frames, feats: feats, voiceprint: vp).sendSignalToRust();
    try {
      final v = await answer.timeout(const Duration(seconds: 5));
      return (v.ok, v.text);
    } on TimeoutException {
      return (false, 'model suara HP tidak menjawab');
    }
  }

  @override
  String get linkText => _connected
      ? '$_status\nKacamata (atau laptop lewat kacamata) yang mendengarkan; HP meminjamkan tools-nya dan memeriksa suara pemilik untuk kacamata.'
      : '$_status\nHP sendiri yang mendengarkan "${_raw?.wake ?? 'sora'}" sampai kacamata dekat lagi.';

  @override
  String get blocked {
    if (_perms.isEmpty || (_perms['Mikrofon'] == true && !_bluetoothMissing)) return '';
    return glassesEnabled
        ? 'Izinkan mikrofon dan Bluetooth di menu Perangkat & izin.'
        : 'Izinkan mikrofon di menu Perangkat & izin.';
  }

  @override
  bool get glassesListening => _connected && view != null && !view!.ear;

  @override
  void startEnroll() => PhoneCommandStartEnroll().sendSignalToRust();
  @override
  void forgetVoice() => PhoneCommandForgetVoice().sendSignalToRust();
  @override
  void setThreshold(double v) => PhoneCommandSetThreshold(value: v).sendSignalToRust();
  @override
  void setSpeak(bool on) {
    PhoneCommandSetSpeak(on: on).sendSignalToRust();
    _settings.push({'speak': on});
  }

  @override
  void setVoiceprint(String json) => PhoneCommandSetVoiceprint(json: json).sendSignalToRust();
  @override
  void play(Uint8List pcm) => PhonePlay().sendSignalToRust(pcm);
  @override
  void clearNotice() {}

  @override
  List<SettingsSection> get extraSettings => const [];

  @override
  void dispose() {
    _life.dispose();
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}
