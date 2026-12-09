// Sora on a phone: the Dart voice loop is the ear and the server's chat is the brain (035-drop-rust); this engine
// draws the loop's view, and owns Android's permissions and foreground service.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:material_ui/material_ui.dart';
import 'package:notification_listener_service/notification_listener_service.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import 'package:sora/features/assistant/phone_tools/tools/location_tool.dart';
import 'package:sora/features/chat/data/chat_bridge.dart';
import 'package:sora/features/chat/data/chat_transport_server.dart' show speakAloud, voiceMode, whereAmI;
import 'package:sora/core/network/api_client.dart';
import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/features/settings/data/settings_sync_repository.dart';
import 'package:sora/features/calendar/data/calendar_repository.dart';

import 'assist_bridge.dart';
import 'engine_texts.dart';
import 'sora_view_native.dart';
import 'voice_loop.dart';

/// A phone's capabilities: its permissions.
List<Capability> phoneCapabilities(Map<String, bool> perms) => [
  for (final e in perms.entries) capability(e.key, granted: e.value),
];

/// [f], with each call starting only after the previous one finished (failed or not); each call keeps its own result.
Future<T> Function(A) oneAtATime<A, T>(Future<T> Function(A) f) {
  Future<void> last = Future.value();
  return (A arg) {
    final next = last.then((_) => f(arg));
    last = next.then(
      (_) {},
      onError: (Object _) {},
    ); // the failure still reaches this call's caller through $next
    return next;
  };
}

/// What [PhoneEngine.ensure] decides, outside the widget: every key granted → true and no page; nothing can be shown
/// (the app not in front, or no page hook) → false; else the page's own answer. The page is asked for missing keys
/// only, in the order the action named them.
Future<bool> ensureGate({
  required List<String> keys,
  required Map<String, bool> granted,
  required bool inFront,
  required Future<bool?> Function(List<String> keys)? page,
}) async {
  final missing = [
    for (final k in keys)
      if (granted[capabilityKey(k)] != true) capabilityKey(k),
  ];
  if (missing.isEmpty) return true;
  if (!inFront || page == null) return false;
  return await page(missing) == true;
}

class PhoneEngine extends Engine {
  PhoneEngine({
    required this._settings,
    required this._calendar,
    required ApiClient api,
  }) {
    _loop = VoiceLoop(
      api: api,
      onVoiceprint: (json) => _settings.push({'voiceprint': json}),
      language: () => engineTexts.localeName,
      bgWake: false,
      onWake: _onWake,
    )..addListener(_changed);
    // Off screen the mic closes: held open it switches off "Ok Google" (this phone's DSP can't share it).
    _life = AppLifecycleListener(
      onStateChange: (s) {
        final front = s == AppLifecycleState.resumed;
        _loop.front(front);
        if (front) unawaited(_refreshDefaultAssistant());
      },
    );
    voiceMode = _loop.voiceMode;
    speakAloud = _loop.speakText;
    whereAmI = LocationTool().quick;
    // the assistant card (Android's assistant gesture) talks to this same Sora
    AssistBridge(this, _loop);
  }

  final SettingsSyncRepository _settings;
  final CalendarRepository _calendar;
  late final VoiceLoop _loop;
  late final AppLifecycleListener _life;
  String? _session;
  bool _started = false;
  final _perms = <String, bool>{};

  void _changed() {
    final n = _loop.view, o = _raw;
    final levelsOnly =
        o != null &&
        n.copyWith(micLevel: o.micLevel, speakLevel: o.speakLevel) == o;
    _raw = n;
    publish(soraViewFromVoice(n), levelsOnly: levelsOnly);
  }

  VoiceView? _raw;

  @override
  void setCameraCapture(Future<Attachment?> Function()? fn) => _loop.setCameraCapture(fn);

  @override
  void askTyped(String text) => _loop.type(text);

  @override
  List<DeviceStatus> get devices => [
    // This app is the phone, so it's online whenever it's drawing.
    DeviceStatus(
      icon: TablerIcons.deviceMobile,
      label: engineTexts.shellDevicePhone,
      on: true,
    ),
    DeviceStatus(
      icon: TablerIcons.deviceDesktop,
      label: engineTexts.shellDeviceComputer,
      on: (_raw?.lanPeers ?? const []).contains('laptop'),
    ),
  ];

  @override
  List<Capability> get capabilities => phoneCapabilities(_perms);

  @override
  Set<String> get requiredPermissions => const {'Mikrofon'};

  @override
  Future<void> refreshPermissions() async {
    final p = {
      'Mikrofon': await Permission.microphone.isGranted,
      'Lokasi': await Permission.locationWhenInUse.isGranted,
      'Notifikasi app': await Permission.notification.isGranted,
      'Baca notifikasi (pesan)':
          await NotificationListenerService.isPermissionGranted(),
      'Kontak': await Permission.contacts.isGranted,
      'Telepon': await Permission.phone.isGranted,
      'Kalender': await _calendar.connected(),
      'Tampil di atas app lain': await Permission.systemAlertWindow.isGranted,
    };
    _perms
      ..clear()
      ..addAll(p);
    unawaited(_refreshDefaultAssistant());
    notifyListeners();
  }

  // Android's permission_handler refuses a request while another is open (seen in a crash report: "Izinkan semua"
  // tapped again mid-loop); every caller (that page, its row buttons, onboarding) goes through this queue.
  late final _grantNext = oneAtATime(_grant);

  @override
  Future<void> grant(String name) => _grantNext(name);

  Future<void> _grant(String name) async {
    name = capabilityKey(name);
    switch (name) {
      case 'Mikrofon':
        await Permission.microphone.request();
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
    if (_started) {
      await _startService();
    } else if (s != null && !holdStart) {
      await start(s);
    }
  }

  /// Sora's voice loop, with or without the mic: typed chat needs none, and the mic is asked for when voice needs it
  /// ([ensureMic]). The foreground service (keeps listening with the screen off) follows once the mic is granted.
  @override
  Future<void> start(String session) async {
    _session = session;
    if (_started) return;
    _started = true;
    notifyListeners();
    await _loop.start();
    if (_perms.isEmpty) await refreshPermissions();
    unawaited(_refreshDefaultAssistant());
    await _startService();
  }

  bool _service = false;

  /// Android refuses a microphone (or location) foreground service without that permission: start it once the mic
  /// is granted, with location only when that is granted too.
  Future<void> _startService() async {
    if (_service || _perms['Mikrofon'] != true) return;
    _service = true;
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'sora',
        channelName: engineTexts.engineNotifyChannel,
      ),
      iosNotificationOptions: const IOSNotificationOptions(),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
        allowWakeLock: true,
      ),
    );
    await FlutterForegroundTask.startService(
      serviceTypes: [
        ForegroundServiceTypes.microphone,
        if (_perms['Lokasi'] == true) ForegroundServiceTypes.location,
      ],
      notificationTitle: 'Sora',
      notificationText: engineTexts.engineNotifyReady,
    );
  }

  late final _ensureNext = oneAtATime(_ensure);

  /// Asks for what an action needs, through the explanation page; the answer is whether all of it is granted.
  @override
  Future<bool> ensure(List<String> keys) => _ensureNext(keys);

  Future<bool> _ensure(List<String> keys) async {
    await refreshPermissions();
    // no page can open with the app off screen (the assistant card, a scheduled action): the action stops
    return ensureGate(
      keys: keys,
      granted: _perms,
      inFront:
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
      page: askPage,
    );
  }

  @override
  Future<bool> deniedForGood(String name) async =>
      switch (capabilityKey(name)) {
        'Mikrofon' => await Permission.microphone.isPermanentlyDenied,
        'Lokasi' => await Permission.locationWhenInUse.isPermanentlyDenied,
        'Notifikasi app' => await Permission.notification.isPermanentlyDenied,
        'Kontak' => await Permission.contacts.isPermanentlyDenied,
        'Telepon' => await Permission.phone.isPermanentlyDenied,
        'Tampil di atas app lain' =>
          await Permission.systemAlertWindow.isPermanentlyDenied,
        // the others open their own page or integration, not the system dialog
        _ => false,
      };

  @override
  bool get started => _started;

  /// Signed in again: the session token is read by [ApiClient] on every call, so only the account's view changes.
  @override
  void session(String token) => _session = token;

  @override
  String get blocked => ''; // the loop runs without the mic; voice asks for it (ensureMic)

  @override
  String get voiceBlocked =>
      _perms['Mikrofon'] == false ? engineTexts.engineBlockedMic : '';

  @override
  void startEnroll() => _loop.startEnroll();
  @override
  void forgetVoice() => _loop.forgetVoice();
  @override
  void setThreshold(double v) => _loop.setThreshold(v);
  @override
  void setSpeak(bool on) {
    _loop.setSpeak(on);
    _settings.push({'speak': on});
  }

  Future<void> _refreshDefaultAssistant() async {
    final ok = await AssistBridge.isAssistant().catchError((_) => false);
    _loop.setBackgroundWake(ok);
  }

  Future<bool> _onWake({required bool front}) async {
    if (front) {
      final open = openChat;
      if (open != null && !open()) return false;
      return true;
    }
    final ok = await AssistBridge.isAssistant().catchError((_) => false);
    _loop.setBackgroundWake(ok);
    if (!ok) return false;
    return AssistBridge.showCard().catchError((_) => false);
  }

  @override
  void setHandsFree(bool on) {
    _loop.setHandsFree(on);
    _settings.push({'hands_free': on});
    if (on) {
      unawaited(_startService());
      unawaited(_refreshDefaultAssistant());
    }
  }

  @override
  void setVoiceprint(String json) => _loop.setVoiceprint(json);
  @override
  void play(Uint8List pcm) => unawaited(_loop.play(pcm));
  @override
  void clearNotice() {}

  @override
  List<SettingsSection> get extraSettings => const [];

  @override
  void dispose() {
    _life.dispose();
    _loop.dispose();
    super.dispose();
  }
}
