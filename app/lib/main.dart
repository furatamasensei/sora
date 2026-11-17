// Yui companion: keeps this phone linked to the glasses over Bluetooth and lends them the phone's
// abilities (messages, calls, calendar, music, navigation, GPS). The glasses work without it; with it
// they can do more. Runs as a foreground service so it keeps working with the screen off.
// On a computer the same app is the hub instead (desktop.dart, Rust in native/hub).
import 'package:rinf/rinf.dart';

import 'src/bindings/bindings.dart';

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:geolocator/geolocator.dart';
import 'package:notification_listener_service/notification_listener_service.dart';
import 'package:permission_handler/permission_handler.dart';

import 'bridge.dart';
import 'desktop.dart';

import 'package:window_manager/window_manager.dart';

import 'tools.dart';

Future<void> main() async {
  await initializeRust(assignRustSignal);
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isAndroid) FlutterForegroundTask.initCommunicationPort();
  if (!Platform.isAndroid) {
    // Our own title bar (desktop.dart) replaces the OS one.
    WindowManager.instance.getCurrent()?.titleBarStyle = TitleBarStyle.hidden;
  }
  runApp(const YuiApp());
}

/// Light or dark, switched from the desktop's bottom bar.
final themeMode = ValueNotifier(ThemeMode.light);

/// The desktop UI is shrunk into its island pill (no window frame then: the pill draws its own shape).
final islandMode = ValueNotifier(false);

class YuiApp extends StatelessWidget {
  const YuiApp({super.key});

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder(valueListenable: themeMode, builder: (context, mode, _) => _app(mode));

  Widget _app(ThemeMode mode) => MaterialApp(
    title: 'Fenan',
    debugShowCheckedModeBanner: false,
    themeMode: mode,
    theme: ThemeData(colorSchemeSeed: const Color(0xFF8E7CC3), fontFamily: 'Inter'),
    darkTheme: ThemeData(colorSchemeSeed: const Color(0xFF8E7CC3), brightness: Brightness.dark, fontFamily: 'Inter'),
    // Phone = companion lending its tools to the glasses; computer = the hub with the voice chat.
    // Frameless window: draws the border/shadow and native resize edges (Linux) the OS frame gave.
    builder: Platform.isAndroid
        ? null
        : (context, child) {
            // The frame draws its 1 px border in dividerColor, a bright line on the dark theme: transparent
            // there, for the frame only (the app below keeps its own theme).
            final t = Theme.of(context);
            // Our own frame (window_manager's VirtualWindowFrame paints a BoxShadow under the whole window,
            // which showed as a grey box around the island). Same widgets in both modes, so the app below is
            // never remounted: the island just drops the border and the resize edges.
            return ValueListenableBuilder(
              valueListenable: islandMode,
              builder: (context, island, _) => DragToResizeArea(
                enableResizeEdges: island ? const [] : null,
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: island || t.brightness == Brightness.dark ? Colors.transparent : t.dividerColor,
                    ),
                    borderRadius: BorderRadius.circular(island ? 0 : 6),
                  ),
                  child: ClipRRect(borderRadius: BorderRadius.circular(island ? 0 : 6), child: child!),
                ),
              ),
            );
          },
    home: Platform.isAndroid ? const Home() : const DesktopHome(),
  );
}

class Home extends StatefulWidget {
  const Home({super.key});

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  final _log = <String>[];
  String _status = 'belum mulai';
  Bridge? _bridge;
  StreamSubscription<Position>? _gps;
  final _perm = <String, bool>{};

  void log(String s) {
    final t = TimeOfDay.now().format(context);
    setState(() {
      _log.insert(0, '$t  $s');
      if (_log.length > 200) _log.removeLast();
    });
  }

  @override
  void initState() {
    super.initState();
    _refreshPermissions();
  }

  Future<void> _refreshPermissions() async {
    final p = {
      'Bluetooth': await Permission.bluetoothConnect.isGranted && await Permission.bluetoothScan.isGranted,
      'Lokasi': await Permission.locationWhenInUse.isGranted,
      'Notifikasi app': await Permission.notification.isGranted,
      'Baca notifikasi (pesan)': await NotificationListenerService.isPermissionGranted(),
      'Kontak': await Permission.contacts.isGranted,
      'Telepon': await Permission.phone.isGranted,
      'Kalender': await Permission.calendarFullAccess.isGranted,
      'Tampil di atas app lain': await Permission.systemAlertWindow.isGranted,
    };
    setState(
      () => _perm
        ..clear()
        ..addAll(p),
    );
  }

  Future<void> _grant(String name) async {
    switch (name) {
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
    await _refreshPermissions();
  }

  Future<void> _start() async {
    if (_bridge != null) return;
    await FlutterForegroundTask.requestIgnoreBatteryOptimization();
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(channelId: 'yui', channelName: 'Fenan tersambung'),
      iosNotificationOptions: const IOSNotificationOptions(),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
        allowWakeLock: true,
      ),
    );
    await FlutterForegroundTask.startService(
      serviceTypes: [ForegroundServiceTypes.connectedDevice, ForegroundServiceTypes.location],
      notificationTitle: 'Fenan',
      notificationText: 'HP tersambung ke kacamata',
    );
    final b = Bridge(deviceName: 'HP Android', tools: phoneTools, run: runPhoneTool, log: log);
    b.status.stream.listen((s) => setState(() => _status = s));
    _bridge = b;
    unawaited(b.start());
    // GPS for nearby search and navigation; every 50 m is plenty and kind to the battery.
    if (await Permission.locationWhenInUse.isGranted) {
      _gps = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 50),
      ).listen((p) => b.sendLocation(p.latitude, p.longitude));
    }
    log('layanan dimulai');
  }

  @override
  void dispose() {
    _gps?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final allGranted = _perm.isNotEmpty && _perm.values.every((v) => v);
    return WithForegroundTask(
      child: Scaffold(
        appBar: AppBar(title: const Text('Fenan')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: ListTile(
                leading: Icon(_bridge?.connected == true ? TablerIcons.bluetoothConnected : TablerIcons.bluetooth),
                title: Text(_status),
                subtitle: const Text(
                  'Kacamata tetap jalan tanpa HP; dengan HP, Fenan bisa baca & balas pesan, menelepon, cek kalender, musik, dan navigasi.',
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text('Izin', style: Theme.of(context).textTheme.titleMedium),
            for (final e in _perm.entries)
              ListTile(
                dense: true,
                leading: Icon(
                  e.value ? TablerIcons.circleCheck : TablerIcons.alertCircle,
                  color: e.value ? Colors.green : Colors.orange,
                ),
                title: Text(e.key),
                trailing: e.value ? null : TextButton(onPressed: () => _grant(e.key), child: const Text('Izinkan')),
              ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _bridge == null ? _start : null,
              icon: const Icon(TablerIcons.link),
              label: Text(
                _bridge == null
                    ? (allGranted ? 'Hubungkan ke kacamata' : 'Hubungkan (sebagian izin belum)')
                    : 'Berjalan',
              ),
            ),
            const SizedBox(height: 16),
            Text('Aktivitas', style: Theme.of(context).textTheme.titleMedium),
            for (final l in _log) Text(l, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
          ],
        ),
      ),
    );
  }
}
