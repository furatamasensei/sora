// Fenan on a phone: the same Sora as on the desktop, drawn the same way. Rust (native/hub/src/phone.rs) is
// the ear and brain while the phone is away from the glasses; this draws its `PhoneView`, keeps the
// Bluetooth link to the glasses (bridge.dart), lends them the phone's tools and runs the voice check for them.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as m;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_sign_in/google_sign_in.dart' show GoogleSignInException, GoogleSignInExceptionCode;
import 'package:material_ui/material_ui.dart';
import 'package:notification_listener_service/notification_listener_service.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import 'bridge.dart';
import 'common.dart';
import 'glasses.dart';
import 'session.dart';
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

  /// The signed-in session token (every AI call goes through the Sorarin server with it).
  String? _session;
  Profile? _profile;
  bool _signingIn = false;

  /// Onboarding starts Sora itself, at the voice step: granting the mic earlier must not start the recording.
  bool _holdStart = false;

  /// False until onboarding (or the launch check) is done: the main screen never shows before it.
  bool _ready = false;
  bool _showHeard = false;
  Timer? _hideHeard;
  DateTime _spoke = DateTime(0);

  /// Same rules as the desktop: new words or a voice show the transcript, it fades 4 s into silence.
  /// The session is gone (signed out, or refused by the server): sign in again, then hand Sora the new token.
  Future<void> _signInAgain() async {
    if (_signingIn) return;
    _signingIn = true;
    await signOut();
    if (!mounted) return;
    final t = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const PopScope(canPop: false, child: _Login())),
    );
    _session = t;
    if (t != null) PhoneCommandSession(token: t).sendSignalToRust();
    final p = await profile();
    if (mounted) setState(() => _profile = p);
    _signingIn = false;
  }

  void _onView(PhoneView n) {
    if (n.signedOut) unawaited(_signInAgain());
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

  /// First use goes through onboarding (permissions each with its reason first: Google Play's prominent-disclosure
  /// rule). Starts once Bluetooth and the mic may be used.
  Future<void> _boot() async {
    _session = await savedSession();
    if (_session == null && mounted) {
      // no way past the sign-in page: no back gesture, it only closes with a session
      _session = await Navigator.push<String>(
        context,
        MaterialPageRoute(builder: (_) => const PopScope(canPop: false, child: _Login())),
      );
    }
    unawaited(profile().then((p) => mounted ? setState(() => _profile = p) : null));
    await refreshPermissions();
    final prefs = await SharedPreferences.getInstance();
    final first = prefs.getBool('onboarded') != true;
    if (mounted && first) {
      _holdStart = true;
      // no back gesture: the last step's button is the only way to the home screen
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => PopScope(canPop: false, child: _Onboarding(home: this))),
      );
      _holdStart = false;
      await prefs.setBool('onboarded', true);
    } else if (mounted && _link.perms.containsValue(false)) {
      // shortcut: later launches reopen it while anything is missing; remember "Lanjut" if that nags
      await Navigator.push(context, MaterialPageRoute(builder: (_) => _Permissions(home: this)));
    }
    if (mounted) setState(() => _ready = true);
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
    if (_bridge == null && !_holdStart && _link.perms['Mikrofon'] == true && _link.perms['Bluetooth'] == true) await start();
  }

  /// Foreground service (keeps working with the screen off), the glasses link and Sora's brain.
  Future<void> start() async {
    if (_bridge != null) return;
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
    PhoneCommandStart(env: sessionEnv(_session!), tools: jsonEncode(phoneTools)).sendSignalToRust();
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
    if (!_ready) return const Scaffold();
    final missingPerm = _link.perms.isNotEmpty && (_link.perms['Mikrofon'] != true || _link.perms['Bluetooth'] != true);
    return Scaffold(
      drawer: Drawer(
        child: SafeArea(
          child: ListView(
            children: [
              ListTile(
                leading: const Icon(TablerIcons.shieldCheck),
                title: const Text('Izin'),
                onTap: () {
                  Navigator.pop(context);
                  Navigator.push(context, MaterialPageRoute(builder: (_) => _Permissions(home: this)));
                },
              ),
              ListTile(
                leading: const Icon(TablerIcons.eyeglass),
                title: const Text('Kacamata'),
                onTap: () {
                  Navigator.pop(context);
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => GlassesPage(bridge: _bridge, signedOut: _signInAgain)),
                  );
                },
              ),
              ListTile(
                leading: const Icon(TablerIcons.settings),
                title: const Text('Pengaturan'),
                onTap: () {
                  Navigator.pop(context);
                  Navigator.push(context, MaterialPageRoute(builder: (_) => _Settings(home: this)));
                },
              ),
            ],
          ),
        ),
      ),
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
                if (missingPerm) const Text('Izinkan mikrofon dan Bluetooth di menu Izin.', textAlign: TextAlign.center),
                if (v != null && !v.ear && v.aiMissing.isEmpty && _link.connected)
                  Text('Kacamata yang mendengarkan', style: t.bodySmall),
              ],
            ),
            Positioned(
              left: 8,
              top: 8,
              // Builder: openDrawer needs a context under this Scaffold
              child: Builder(
                builder: (ctx) => IconButton(
                  tooltip: 'Menu',
                  icon: const Icon(TablerIcons.menu2, size: 20),
                  onPressed: () => Scaffold.of(ctx).openDrawer(),
                ),
              ),
            ),
            Positioned(
              right: 8,
              top: 8,
              child: IconButton(
                tooltip: 'Profil',
                icon: _Avatar(_profile, radius: 18),
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => _ProfilePage(home: this))),
              ),
            ),
            const Positioned(left: 24, bottom: 18, child: ThemeSwitch()),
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

  @override
  void initState() {
    super.initState();
    _sub = PhoneView.rustSignalStream.listen((p) => setState(() => _v = p.message));
  }

  @override
  void dispose() {
    _sub.cancel();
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

/// Per permission: Sora's clip (`assets/onboarding/<clip>.pcm`), also the shape the orb takes (`ringShapes`).
const _permClip = {
  'Mikrofon': 'mic',
  'Bluetooth': 'bluetooth',
  'Lokasi': 'location',
  'Notifikasi app': 'notif',
  'Baca notifikasi (pesan)': 'notif_read',
  'Kontak': 'contacts',
  'Telepon': 'phone',
  'Kalender': 'calendar',
  'Tampil di atas app lain': 'overlay',
};

/// Sora can't work without these, so onboarding has no "Lewati" for them.
const _required = {'Mikrofon', 'Bluetooth'};

/// First use, one screen: Sora's orb stays put and speaks each step (prerecorded clips, no tokens);
/// only the text and buttons below it slide. welcome → info → each missing permission → voice → glasses → done.
class _Onboarding extends StatefulWidget {
  const _Onboarding({required this.home});
  final _PhoneHomeState home;

  @override
  State<_Onboarding> createState() => _OnboardingState();
}

class _OnboardingState extends State<_Onboarding> {
  late final List<String> _steps = [
    'welcome',
    'info',
    for (final e in widget.home._link.perms.entries)
      if (!e.value) e.key,
    'voice',
    'glasses', // after voice: that step started the Bluetooth link the camera preview comes over
    'done',
  ];
  int _i = 0;
  DateTime _talkingUntil = DateTime(0); // the clip playing ends then: the bottom glow follows it
  bool _recorded = false; // the voice step only ends after a recording actually ran
  bool _denied = false; // a required permission was refused: send them to the system settings instead
  PhoneView? _v;
  late final StreamSubscription _sub;
  late final AppLifecycleListener _life;

  String get _step => _steps[_i];

  @override
  void initState() {
    super.initState();
    _sub = PhoneView.rustSignalStream.listen((p) {
      setState(() => _v = p.message);
      if (p.message.enrollStep > 0) _recorded = true;
      if (_step == 'voice' && _recorded && p.message.voice >= 0 && p.message.enrollStep == 0) _next();
    });
    // back from the system settings: a permission granted there moves on by itself
    _life = AppLifecycleListener(
      onResume: () async {
        await widget.home.refreshPermissions();
        if (mounted && widget.home._link.perms[_step] == true) _next();
      },
    );
    _enter();
  }

  @override
  void dispose() {
    PhonePlay().sendSignalToRust(Uint8List(0)); // stop a clip still playing
    _sub.cancel();
    _life.dispose();
    super.dispose();
  }

  /// Plays the step's clip; resolves once it has played out.
  Future<void> _say(String clip) async {
    final pcm = (await rootBundle.load('assets/onboarding/$clip.pcm')).buffer.asUint8List();
    PhonePlay().sendSignalToRust(pcm);
    final length = Duration(milliseconds: pcm.length * 1000 ~/ 48000 + 300); // 24 kHz × 2 bytes
    _talkingUntil = DateTime.now().add(length);
    await Future.delayed(length);
  }

  Future<void> _enter() async {
    final step = _step;
    if (step == 'glasses') return; // no clip recorded for it
    final clip = _permClip[step] ?? step;
    await _say(clip);
    // Sora's own voice must not end up in the recording: the mic opens only after she has finished.
    if (step == 'voice' && mounted && _step == 'voice') {
      // first use records afresh, even if an old voiceprint survived (an update over a dev install)
      PhoneCommandForgetVoice().sendSignalToRust();
      await widget.home.start();
    }
  }

  void _next() {
    if (_i == _steps.length - 1) return;
    setState(() {
      _i++;
      _denied = false;
    });
    _enter();
  }

  Future<void> _grant() async {
    final name = _step;
    if (_denied) {
      await openAppSettings();
      return;
    }
    await widget.home.grant(name);
    if (!mounted || _step != name) return;
    if (widget.home._link.perms[name] == true) {
      _next();
    } else if (_required.contains(name)) {
      setState(() => _denied = true);
    } else {
      _next();
    }
  }

  Widget _page(TextTheme t, {required String title, required Widget body, required List<Widget> actions}) =>
      Column(
        key: ValueKey(_i),
        children: [
          Text(title, style: t.headlineSmall, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          body,
          const Spacer(),
          ...actions,
        ],
      );

  Widget _content(TextTheme t) {
    Text body(String s) => Text(s, textAlign: TextAlign.center, style: t.bodyLarge);
    Widget primary(String label, VoidCallback onTap) =>
        SizedBox(width: double.infinity, child: FilledButton(onPressed: onTap, child: Text(label)));
    switch (_step) {
      case 'welcome':
        return _page(
          t,
          title: 'Hai, aku Sora',
          body: body('Asisten suara di kacamata dan HP-mu. Panggil "Sora", lalu bilang yang kamu mau.'),
          actions: [primary('Mulai', _next)],
        );
      case 'info':
        return _page(
          t,
          title: 'Beberapa izin dulu',
          body: body('Supaya Sora bisa membantu, ada beberapa izin yang dibutuhkan. Dijelaskan satu per satu.'),
          actions: [primary('Oke, lanjut', _next)],
        );
      case 'voice':
        final v = _v;
        final recording = v != null && v.enrollStep > 0;
        return _page(
          t,
          title: 'Kenalan dengan suaramu',
          body: Column(
            spacing: 8,
            children: [
              body(recording ? 'Rekam ${v.enrollStep}/${v.enrollTotal}: ucapkan' : 'Dengarkan Sora dulu, ya.'),
              if (recording) Text('"${v.enrollLine}"', style: t.titleLarge, textAlign: TextAlign.center),
            ],
          ),
          actions: const [],
        );
      case 'glasses':
        return _page(
          t,
          title: 'Punya kacamata Sorarin?',
          body: body('Pasangkan sekarang supaya Sora ikut di kacamata. Bisa juga nanti lewat menu Kacamata.'),
          actions: [
            primary('Pasangkan', () async {
              final home = widget.home;
              await Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => PairingPage(bridge: home._bridge, signedOut: home._signInAgain)),
              );
              if (mounted) _next();
            }),
            TextButton(onPressed: _next, child: const Text('Lewati')),
          ],
        );
      case 'done':
        return _page(
          t,
          title: 'Semua siap!',
          body: body('Panggil "Sora" kapan saja kamu butuh.'),
          actions: [primary('Mantap! Lanjut ke home', () => Navigator.pop(context))],
        );
      default:
        final name = _step;
        return _page(
          t,
          title: name,
          body: body(_denied ? 'Izin ini wajib. Aktifkan di pengaturan HP, lalu kembali ke sini.' : _why[name] ?? ''),
          actions: [
            primary(_denied ? 'Buka pengaturan HP' : 'Izinkan', _grant),
            if (!_required.contains(name)) TextButton(onPressed: _next, child: const Text('Lewati')),
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final speaking = (_v?.speakLevel ?? 0) > 0.02;
    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            // the home screen's bottom glow, here following Sora's voice
            Positioned.fill(
              child: IgnorePointer(
                child: VoiceGlow(
                  level: () => _v?.speakLevel ?? 0,
                  active: () => DateTime.now().isBefore(_talkingUntil),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 48, 32, 24),
              child: Column(
                children: [
                  VoiceRing(
                    state: _step == 'voice' && !speaking
                        ? VoiceRingState.listening
                        : speaking
                        ? VoiceRingState.speaking
                        : VoiceRingState.idle,
                    level: widget.home._voice,
                    size: 200,
                    shape: _permClip[_step], // the orb becomes the permission's icon
                  ),
                  const SizedBox(height: 40),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 300),
                      transitionBuilder: (child, a) {
                        // the incoming step slides in from the right, the outgoing one leaves to the left
                        final incoming = child.key == ValueKey(_i);
                        final from = Offset(incoming ? 0.15 : -0.15, 0);
                        return FadeTransition(
                          opacity: a,
                          child: SlideTransition(
                            position: Tween(begin: from, end: Offset.zero).animate(a),
                            child: child,
                          ),
                        );
                      },
                      child: _content(t),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: 6,
                    children: [
                      for (var j = 0; j < _steps.length; j++)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 300),
                          width: j == _i ? 16 : 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: j == _i ? t.bodyLarge?.color : t.bodyLarge?.color?.withValues(alpha: 0.25),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Why Sora needs each permission, shown before Android's own dialog.
const _why = {
  'Mikrofon': 'Mendengar panggilan "Sora" dan perintahmu.',
  'Bluetooth': 'Tersambung ke kacamata.',
  'Lokasi': 'Mencari tempat terdekat dan memandu jalan.',
  'Notifikasi app': 'Menampilkan bahwa Sora sedang aktif di latar belakang.',
  'Baca notifikasi (pesan)': 'Membacakan pesan yang masuk saat kamu minta.',
  'Kontak': 'Menemukan orang yang kamu sebut untuk ditelepon atau dikirimi pesan.',
  'Telepon': 'Menelepon saat kamu minta.',
  'Kalender': 'Membaca dan menambah agenda saat kamu minta.',
  'Tampil di atas app lain': 'Membuka Maps, musik, atau telepon saat HP di saku.',
};

/// The permissions page: each one with its reason, asked for only when the user taps.
class _Permissions extends StatefulWidget {
  const _Permissions({required this.home});
  final _PhoneHomeState home;

  @override
  State<_Permissions> createState() => _PermissionsState();
}

class _PermissionsState extends State<_Permissions> {
  Future<void> _grant(String name) async {
    await widget.home.grant(name);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final perms = widget.home._link.perms;
    // These two open a system settings screen instead of a dialog, so "all" leaves them to their own button.
    const settingsScreens = {'Baca notifikasi (pesan)', 'Tampil di atas app lain'};
    final missing = [for (final e in perms.entries) if (!e.value && !settingsScreens.contains(e.key)) e.key];
    return Scaffold(
      appBar: AppBar(title: const Text('Izin')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
        children: [
          Text(
            'Sora butuh izin berikut untuk bekerja. Izin yang tidak kamu berikan hanya mematikan fitur terkait.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          for (final e in perms.entries)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                e.value ? TablerIcons.circleCheck : TablerIcons.alertCircle,
                color: e.value ? Colors.green : Colors.orange,
              ),
              title: Text(e.key),
              subtitle: Text(_why[e.key] ?? ''),
              trailing: e.value ? null : TextButton(onPressed: () => _grant(e.key), child: const Text('Izinkan')),
            ),
          const SizedBox(height: 16),
          if (missing.isNotEmpty)
            FilledButton(
              onPressed: () async {
                for (final name in missing) {
                  await _grant(name);
                }
              },
              child: const Text('Izinkan semua'),
            ),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Lanjut')),
        ],
      ),
    );
  }
}

/// Sign-in page: the only way into the app; closes with the session token.
class _Login extends StatefulWidget {
  const _Login();

  @override
  State<_Login> createState() => _LoginState();
}

class _LoginState extends State<_Login> {
  bool _busy = false;
  String _error = '';

  Future<void> _signIn() async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final token = await signInWithGoogle();
      if (mounted) Navigator.pop(context, token);
    } on GoogleSignInException catch (e) {
      // closing Google's picker is not an error
      final quiet = e.code == GoogleSignInExceptionCode.canceled || e.code == GoogleSignInExceptionCode.interrupted;
      if (mounted) setState(() => _error = quiet ? '' : 'Gagal masuk: ${e.description ?? e.code.name}');
    } catch (e) {
      if (mounted) setState(() => _error = 'Gagal masuk: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(32, 48, 32, 32),
          child: Column(
            children: [
              VoiceRing(state: VoiceRingState.idle, level: () => 0, size: 200),
              const SizedBox(height: 40),
              Text('Sora', style: t.headlineSmall),
              const SizedBox(height: 12),
              Text('Masuk untuk mulai memakai Sora.', style: t.bodyLarge, textAlign: TextAlign.center),
              const Spacer(),
              if (_error.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    _error,
                    textAlign: TextAlign.center,
                    style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error),
                  ),
                ),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _busy ? null : _signIn,
                  icon: const Icon(TablerIcons.brandGoogle, size: 20),
                  label: Text(_busy ? 'Masuk…' : 'Masuk dengan Google'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The account's Google photo, or its initial while there is none.
class _Avatar extends StatelessWidget {
  const _Avatar(this.p, {required this.radius});
  final Profile? p;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final photo = p?.photo;
    return CircleAvatar(
      radius: radius,
      backgroundColor: c.surfaceContainerHighest,
      foregroundImage: photo == null ? null : NetworkImage(photo),
      child: p == null
          ? Icon(TablerIcons.user, size: radius)
          : Text(p!.name.characters.first.toUpperCase(), style: TextStyle(fontSize: radius * 0.9)),
    );
  }
}

/// Profile: who is signed in, and signing out.
class _ProfilePage extends StatelessWidget {
  const _ProfilePage({required this.home});
  final _PhoneHomeState home;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final p = home._profile;
    return Scaffold(
      appBar: AppBar(title: const Text('Profil')),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(32, 24, 32, 32),
        child: Column(
          children: [
            _Avatar(p, radius: 44),
            const SizedBox(height: 16),
            if (p != null) Text(p.name, style: t.titleLarge, textAlign: TextAlign.center),
            if (p != null) Text(p.email, style: t.bodyMedium, textAlign: TextAlign.center),
            const Spacer(),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () {
                  Navigator.pop(context);
                  home._signInAgain();
                },
                child: const Text('Keluar'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
