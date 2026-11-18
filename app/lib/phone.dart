// Fenan on a phone: the same Sora as on the desktop, drawn the same way. Rust (native/hub/src/phone.rs) is
// the ear and brain while the phone is away from the glasses; this draws its `PhoneView`, keeps the
// Bluetooth link to the glasses (bridge.dart), lends them the phone's tools and runs the voice check for them.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as m;

import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:notification_listener_service/notification_listener_service.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import 'bridge.dart';
import 'common.dart';
import 'src/bindings/bindings.dart';
import 'tools.dart';
import 'voice_glow.dart';
import 'voice_ring.dart';

/// What the phone side knows beyond Rust's view: the Bluetooth link and the permissions.
class _Link {
  String status = 'belum mulai';
  bool connected = false;
  final perms = <String, bool>{};
}

class PhoneHome extends StatefulWidget {
  const PhoneHome({super.key});

  @override
  State<PhoneHome> createState() => _PhoneHomeState();
}

class _PhoneHomeState extends State<PhoneHome> {
  PhoneView? _v;
  final _link = _Link();
  final _subs = <StreamSubscription>[];
  late final AppLifecycleListener _life;
  Bridge? _bridge;
  StreamSubscription<Position>? _gps;
  int _verifyId = 0;

  bool _showHeard = false;
  Timer? _hideHeard;
  DateTime _spoke = DateTime(0);

  /// Same rules as the desktop: new words or a voice show the transcript, it fades 4 s into silence.
  void _onView(PhoneView n) {
    if (n.speakLevel > 0.02) _spoke = DateTime.now();
    final old = _v;
    final changed = n.heard.isNotEmpty && (old == null || n.heard != old.heard || n.heardId != old.heardId);
    if (changed || (_showHeard && n.micSpeaking)) {
      _showHeard = true;
      _hideHeard?.cancel();
      _hideHeard = Timer(const Duration(seconds: 4), () => mounted ? setState(() => _showHeard = false) : null);
    }
    _v = n;
  }

  @override
  void initState() {
    super.initState();
    // Off screen the mic closes: held open it switches off "Ok Google" (this phone's DSP can't share it).
    _life = AppLifecycleListener(
      onStateChange: (s) => PhoneCommandFront(on: s == AppLifecycleState.resumed).sendSignalToRust(),
    );
    _subs.add(PhoneView.rustSignalStream.listen((p) => setState(() => _onView(p.message))));
    _subs.add(
      PhoneToolCall.rustSignalStream.listen((p) async {
        final c = p.message;
        try {
          final text = await runPhoneTool(c.name, (jsonDecode(c.args) as Map).cast<String, dynamic>());
          PhoneCommandToolResult(id: c.id, ok: true, text: text).sendSignalToRust();
        } catch (e) {
          PhoneCommandToolResult(id: c.id, ok: false, text: '$e').sendSignalToRust();
        }
      }),
    );
    _boot();
  }

  /// Starts by itself once Bluetooth and the mic may be used; the rest is asked for in Pengaturan.
  Future<void> _boot() async {
    await refreshPermissions();
    if (_link.perms['Mikrofon'] != true || _link.perms['Bluetooth'] != true) {
      await [Permission.microphone, Permission.bluetoothScan, Permission.bluetoothConnect].request();
      await refreshPermissions();
    }
    if (_link.perms['Mikrofon'] == true && _link.perms['Bluetooth'] == true) await start();
  }

  Future<void> refreshPermissions() async {
    final p = {
      'Mikrofon': await Permission.microphone.isGranted,
      'Bluetooth': await Permission.bluetoothConnect.isGranted && await Permission.bluetoothScan.isGranted,
      'Lokasi': await Permission.locationWhenInUse.isGranted,
      'Notifikasi app': await Permission.notification.isGranted,
      'Baca notifikasi (pesan)': await NotificationListenerService.isPermissionGranted(),
      'Kontak': await Permission.contacts.isGranted,
      'Telepon': await Permission.phone.isGranted,
      'Kalender': await Permission.calendarFullAccess.isGranted,
      'Tampil di atas app lain': await Permission.systemAlertWindow.isGranted,
    };
    if (mounted) setState(() => _link.perms..clear()..addAll(p));
  }

  Future<void> grant(String name) async {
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
        await Permission.calendarFullAccess.request();
      case 'Tampil di atas app lain':
        // Needed to open Maps / music / the dialer while the phone is in a pocket (background start).
        await FlutterForegroundTask.openSystemAlertWindowSettings();
    }
    await refreshPermissions();
    if (_bridge == null && _link.perms['Mikrofon'] == true && _link.perms['Bluetooth'] == true) await start();
  }

  /// Foreground service (keeps working with the screen off), the glasses link and Sora's brain.
  Future<void> start({String env = ''}) async {
    if (_bridge != null) {
      if (env.isNotEmpty) PhoneCommandStart(env: env, tools: jsonEncode(phoneTools)).sendSignalToRust();
      return;
    }
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(channelId: 'yui', channelName: 'Fenan tersambung'),
      iosNotificationOptions: const IOSNotificationOptions(),
      foregroundTaskOptions: ForegroundTaskOptions(eventAction: ForegroundTaskEventAction.nothing(), allowWakeLock: true),
    );
    await FlutterForegroundTask.startService(
      serviceTypes: [
        ForegroundServiceTypes.connectedDevice,
        ForegroundServiceTypes.location,
        ForegroundServiceTypes.microphone,
      ],
      notificationTitle: 'Fenan',
      notificationText: 'Sora siap',
    );
    final b = Bridge(deviceName: 'HP Android', tools: phoneTools, run: runPhoneTool, log: (_) {}, verify: _verify);
    // Linked to the glasses = they (or the laptop through them) are the brain; otherwise the phone listens.
    b.status.stream.listen((s) {
      setState(() {
        _link.status = s;
        _link.connected = b.connected;
      });
      PhoneCommandEar(on: !b.connected).sendSignalToRust();
    });
    _bridge = b;
    PhoneCommandStart(env: env, tools: jsonEncode(phoneTools)).sendSignalToRust();
    PhoneCommandEar(on: !b.connected).sendSignalToRust();
    unawaited(b.start());
    if (await Permission.locationWhenInUse.isGranted) {
      _gps = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 50),
      ).listen((p) => b.sendLocation(p.latitude, p.longitude));
    }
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
  void dispose() {
    _life.dispose();
    for (final s in _subs) {
      s.cancel();
    }
    _gps?.cancel();
    _hideHeard?.cancel();
    super.dispose();
  }

  bool get _speaking => DateTime.now().difference(_spoke) < const Duration(milliseconds: 800);
  bool get _addressed => _v != null && (_v!.listen == 'awake' || _v!.enrollStep > 0);

  double _micLevel() => _addressed && (_v?.micSpeaking ?? false) ? _v!.micLevel : 0.0;
  // the reply at half strength, as on the desktop
  double _voice() => m.max(_micLevel(), 0.5 * (_v?.speakLevel ?? 0));

  VoiceRingState get _ringState => switch (_v?.listen) {
    _ when _speaking => VoiceRingState.speaking,
    'awake' => VoiceRingState.listening,
    'busy' => VoiceRingState.processing,
    _ => VoiceRingState.idle,
  };

  @override
  Widget build(BuildContext context) {
    final v = _v;
    final t = Theme.of(context).textTheme;
    // Mandatory voice setup gets its own page, as on the desktop.
    if (v != null && v.enrollStep > 0 && v.aiMissing.isEmpty) {
      return Scaffold(
        body: SafeArea(
          child: OrbWithText(
            orb: VoiceRing(state: VoiceRingState.listening, level: _voice, size: 200),
            children: [
              if (_showHeard) Transcript(v.heard, v.heardId),
              Text('Rekam suara ${v.enrollStep}/${v.enrollTotal}: ucapkan', style: t.bodyLarge),
              Text('"${v.enrollLine}"', style: t.titleLarge, textAlign: TextAlign.center),
              if (!v.ear) Text('menyiapkan mikrofon…', style: t.bodySmall),
            ],
          ),
        ),
      );
    }
    final missingPerm = _link.perms.isNotEmpty && (_link.perms['Mikrofon'] != true || _link.perms['Bluetooth'] != true);
    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(child: VoiceGlow(level: _micLevel, active: () => _addressed)),
            ),
            OrbWithText(
              orb: VoiceRing(state: _ringState, level: _voice, size: 200),
              children: [
                if (v != null && _showHeard) Transcript(v.heard, v.heardId),
                if (v != null && v.listen == 'busy' && !_speaking && v.activity.isNotEmpty)
                  Shimmer(child: Text(v.activity, style: t.bodyLarge)),
                if (v != null && v.aiMissing.isNotEmpty)
                  Text('Asisten mati: ${v.aiMissing.join(', ')}', textAlign: TextAlign.center),
                if (missingPerm) const Text('Izinkan mikrofon dan Bluetooth di Pengaturan.', textAlign: TextAlign.center),
                if (v != null && !v.ear && v.aiMissing.isEmpty && _link.connected)
                  Text('Kacamata yang mendengarkan', style: t.bodySmall),
              ],
            ),
            Positioned(
              left: 24,
              bottom: 18,
              child: Row(
                spacing: 21,
                children: [
                  Tooltip(
                    message: 'Pengaturan',
                    child: IconButton(
                      icon: const Icon(TablerIcons.settings, size: 20),
                      onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => _Settings(home: this))),
                    ),
                  ),
                  const ThemeSwitch(),
                ],
              ),
            ),
            Positioned(
              right: 32,
              bottom: 32,
              child: Row(
                spacing: 21,
                children: [
                  // This app is the phone, so it's online whenever it's drawing.
                  const DeviceIcon(icon: TablerIcons.deviceMobile, label: 'HP', on: true),
                  DeviceIcon(
                    icon: TablerIcons.deviceDesktop,
                    label: 'Komputer',
                    on: v?.lanPeers.contains('laptop') ?? false,
                  ),
                  DeviceIcon(icon: TablerIcons.eyeglass, label: 'Kacamata', on: _link.connected, detail: _link.status),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Settings page, the desktop's sections for what a phone has.
class _Settings extends StatefulWidget {
  const _Settings({required this.home});
  final _PhoneHomeState home;

  @override
  State<_Settings> createState() => _SettingsState();
}

class _SettingsState extends State<_Settings> {
  late PhoneView? _v = widget.home._v;
  late final StreamSubscription _sub;
  final _env = TextEditingController();

  @override
  void initState() {
    super.initState();
    _sub = PhoneView.rustSignalStream.listen((p) => setState(() => _v = p.message));
  }

  @override
  void dispose() {
    _sub.cancel();
    _env.dispose();
    super.dispose();
  }

  Widget _section(String title, List<Widget> children) => Padding(
    padding: const EdgeInsets.only(bottom: 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        ...children,
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final v = _v;
    final home = widget.home;
    final small = Theme.of(context).textTheme.bodySmall;
    return Scaffold(
      appBar: AppBar(title: const Text('Pengaturan')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
        children: [
          _section('Kacamata', [
            Text(home._link.status),
            Text(
              home._link.connected
                  ? 'Kacamata (atau laptop lewat kacamata) yang mendengarkan; HP meminjamkan tools-nya dan memeriksa suara pemilik untuk kacamata.'
                  : 'HP sendiri yang mendengarkan "${v?.wake ?? 'sora'}" sampai kacamata dekat lagi.',
              style: small,
            ),
          ]),
          _section('Asisten', [
            if (v != null && v.aiMissing.isNotEmpty) Text('Belum aktif: ${v.aiMissing.join(', ')}'),
            if (v != null && v.wake.isNotEmpty) Text('Kata panggilan: ${v.wake}'),
            if (v != null && v.providers.isNotEmpty) Text(v.providers),
            if (v != null && v.hasTts)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Bacakan jawaban'),
                value: v.speak,
                onChanged: (on) => PhoneCommandSetSpeak(on: on).sendSignalToRust(),
              ),
            TextField(
              controller: _env,
              minLines: 2,
              maxLines: 4,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              decoration: const InputDecoration(hintText: 'Tempel isi .env (kunci API, kata panggilan…)'),
            ),
            OutlinedButton(
              onPressed: () {
                final env = _env.text;
                if (env.trim().isEmpty) return;
                _env.clear(); // saved by Rust in the app's private files; don't keep keys on screen
                home.start(env: env);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Tersimpan. Berlaku saat app dibuka ulang bila asisten sudah berjalan.')),
                );
              },
              child: const Text('Simpan .env'),
            ),
          ]),
          if (v != null)
            _section('Suara pemilik', [
              if (v.voice < 0)
                const Text('Belum direkam: menjawab siapa saja.')
              else ...[
                Text('Ambang kemiripan ${v.voice.toStringAsFixed(2)}'),
                Slider(
                  value: v.voice.clamp(0.2, 0.8),
                  min: 0.2,
                  max: 0.8,
                  onChanged: (x) => PhoneCommandSetThreshold(value: x).sendSignalToRust(),
                ),
              ],
              Wrap(
                spacing: 8,
                children: [
                  FilledButton(
                    onPressed: v.enrollStep > 0 || v.aiMissing.isNotEmpty
                        ? null
                        : () {
                            // Back to home, where the setup page takes over.
                            PhoneCommandStartEnroll().sendSignalToRust();
                            Navigator.pop(context);
                          },
                    child: Text(v.voice < 0 ? 'Rekam suara' : 'Rekam ulang'),
                  ),
                  if (v.voice >= 0)
                    OutlinedButton(
                      onPressed: () {
                        PhoneCommandForgetVoice().sendSignalToRust();
                        Navigator.pop(context);
                      },
                      child: const Text('Lupakan suara'),
                    ),
                ],
              ),
            ]),
          _section('Izin', [
            for (final e in home._link.perms.entries)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  e.value ? TablerIcons.circleCheck : TablerIcons.alertCircle,
                  color: e.value ? Colors.green : Colors.orange,
                ),
                title: Text(e.key),
                trailing: e.value
                    ? null
                    : TextButton(
                        onPressed: () async {
                          await home.grant(e.key);
                          if (mounted) setState(() {});
                        },
                        child: const Text('Izinkan'),
                      ),
              ),
          ]),
          if (v != null)
            _section('Log', [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SelectableText(
                  v.log.join('\n'),
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
              ),
            ]),
        ],
      ),
    );
  }
}
