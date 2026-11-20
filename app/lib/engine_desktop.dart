// Sora on a computer: the Rust hub (native/hub/src/desktop.rs) is the brain and the USB/WiFi link to the glasses;
// this engine turns its `UiView` into the shared `SoraView` and adds the computer's own settings sections.
import 'dart:async';
import 'dart:io' show Platform, Process;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import 'package:universal_ble/universal_ble.dart' show AvailabilityState, UniversalBle;

import 'bridge.dart';
import 'engine.dart';
import 'glasses.dart' show PairFeed;
import 'settings_sync.dart';
import 'src/bindings/bindings.dart';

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
    ? 'Asisten belum siap.'
    : v.mics.isEmpty
    ? 'Komputer ini tidak punya mikrofon, jadi suaramu belum bisa direkam di sini.'
    : v.aiMissing.isNotEmpty
    ? 'Asisten mati: isi ${v.aiMissing.join(', ')} di ${v.envPath}, lalu rekam suara di Pengaturan.'
    : '';

class DesktopEngine extends Engine {
  DesktopEngine() {
    _subs.add(
      UiView.rustSignalStream.listen((p) {
        final n = p.message;
        if (n.pairSeq != 0 && n.pairSeq != raw?.pairSeq) _feed.pairStatus.value = (n.pairState, n.pairText);
        raw = n;
        publish(SoraView.fromDesktop(n));
      }),
    );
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
    _subs.add(VoiceprintSaved.rustSignalStream.listen((p) => pushSettings({'voiceprint': p.message.json})));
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
      DeviceStatus(icon: TablerIcons.deviceMobile, label: 'HP', on: v?.phoneLinked ?? false),
      // This app is the computer, so it's online whenever it's drawing.
      const DeviceStatus(icon: TablerIcons.deviceDesktop, label: 'Komputer', on: true),
      DeviceStatus(
        icon: TablerIcons.eyeglass,
        label: 'Kacamata',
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
  List<Capability> get capabilities => desktopCapabilities(raw, _bt);

  @override
  Future<void> refreshPermissions() async {}

  /// The only permission a computer can lack is macOS's Bluetooth: its System Settings pane grants it.
  @override
  Future<void> grant(String name) async {
    if (name == 'Bluetooth' && Platform.isMacOS) {
      await Process.run('open', ['x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth']);
    }
  }

  /// The hub runs from app start (rinf's main); signing in changes nothing for it.
  @override
  Future<void> start(String session) async {
    if (_started) return;
    _started = true;
    notifyListeners();
    final b = Bridge(
      deviceName: 'Komputer', // native/hub/src/desktop.rs keeps the HP icon off for this name
      tools: const [],
      run: (name, _) async => throw 'komputer tidak meminjamkan tool lewat Bluetooth',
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
  void session(String token) {}

  @override
  String get linkText =>
      [if (raw != null) 'USB/WiFi: ${raw!.linkText}', if (_btStatus.isNotEmpty) 'Bluetooth: $_btStatus'].join('\n');

  @override
  String get voiceBlocked => desktopVoiceBlocker(raw);

  @override
  String get blocked => raw != null && raw!.mics.isEmpty
      ? 'Komputer ini tidak punya mikrofon: Sora tidak bisa mendengar di sini. Ketik pesan, atau pakai kacamata.'
      : '';

  @override
  bool get glassesListening => false;

  @override
  void startEnroll() => UiCommandStartEnroll().sendSignalToRust();
  @override
  void forgetVoice() => UiCommandForgetVoice().sendSignalToRust();
  @override
  void setThreshold(double v) => UiCommandSetThreshold(value: v).sendSignalToRust();
  @override
  void setSpeak(bool on) {
    UiCommandSetSpeak(on: on).sendSignalToRust();
    pushSettings({'speak': on});
  }

  @override
  void setVoiceprint(String json) => UiCommandSetVoiceprint(json: json).sendSignalToRust();
  @override
  void play(Uint8List pcm) => PhonePlay().sendSignalToRust(pcm);
  @override
  void clearNotice() => UiCommandClearNotice().sendSignalToRust();

  @override
  List<SettingsSection> get extraSettings => [
    SettingsSection('Kacamata lewat USB / WiFi', (c) => _UsbSection(this)),
    SettingsSection('Asisten di komputer', (c) => _AssistantSection(this)),
    SettingsSection('WiFi kacamata', (c) => _WifiSection(this)),
    SettingsSection('Bluetooth kacamata', (c) => _BleSection(this)),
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

class _UsbSection extends StatefulWidget {
  const _UsbSection(this.e);
  final DesktopEngine e;

  @override
  State<_UsbSection> createState() => _UsbSectionState();
}

class _UsbSectionState extends State<_UsbSection> {
  String? _port;

  @override
  Widget build(BuildContext context) {
    final v = widget.e.raw;
    if (v == null) return const SizedBox.shrink();
    final port = _port ?? (v.port.isNotEmpty ? v.port : v.ports.firstOrNull);
    final small = Theme.of(context).textTheme.bodySmall;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        if (v.infoText.isNotEmpty) Text(v.infoText),
        if (v.infoHint.isNotEmpty) Text(v.infoHint, style: small),
        Text(v.presenceText),
        if (v.presenceHint.isNotEmpty) Text(v.presenceHint, style: small),
        if (v.corrupt > 0) Text('${v.corrupt} paket rusak', style: small),
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            DropdownButton<String>(
              value: v.ports.contains(port) ? port : null,
              hint: const Text('Port'),
              items: [for (final p in v.ports) DropdownMenuItem(value: p, child: Text(p))],
              onChanged: (p) => setState(() => _port = p),
            ),
            IconButton(
              tooltip: 'Muat ulang port',
              icon: const Icon(TablerIcons.refresh),
              onPressed: () => UiCommandRefreshPorts().sendSignalToRust(),
            ),
            if (v.connected)
              OutlinedButton(onPressed: () => UiCommandDisconnect().sendSignalToRust(), child: const Text('Putuskan'))
            else
              FilledButton(
                onPressed: port == null ? null : () => UiCommandConnect(port: port).sendSignalToRust(),
                child: const Text('Sambungkan'),
              ),
            OutlinedButton(onPressed: () => UiCommandResetBoard().sendSignalToRust(), child: const Text('Reset board')),
            OutlinedButton(
              onPressed: () => UiCommandLook(secs: 10).sendSignalToRust(),
              child: Text(v.camAwake ? 'Kamera aktif' : 'Nyalakan kamera 10 dtk'),
            ),
          ],
        ),
      ],
    );
  }
}

class _AssistantSection extends StatelessWidget {
  const _AssistantSection(this.e);
  final DesktopEngine e;

  @override
  Widget build(BuildContext context) {
    final v = e.raw;
    if (v == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        if (v.costText.isNotEmpty) Text(v.costText),
        if (v.standalone.isNotEmpty)
          Text('Mode mandiri kacamata: ${v.standalone}', style: Theme.of(context).textTheme.bodySmall),
        OutlinedButton(onPressed: () => UiCommandReloadEnv().sendSignalToRust(), child: const Text('Muat ulang .env')),
      ],
    );
  }
}

class _WifiSection extends StatelessWidget {
  const _WifiSection(this.e);
  final DesktopEngine e;

  Future<void> _connect(BuildContext context, String ssid) async {
    final pass = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(ssid),
        content: TextField(
          controller: pass,
          obscureText: true,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Password'),
          onSubmitted: (_) => Navigator.pop(c, true),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Sambungkan')),
        ],
      ),
    );
    if (ok == true) UiCommandWifiConnect(ssid: ssid, password: pass.text).sendSignalToRust();
    pass.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = e.raw;
    if (v == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        if (v.wifiText.isNotEmpty) Text(v.wifiText),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton(
              onPressed: v.wifiScanning ? null : () => UiCommandWifiScan().sendSignalToRust(),
              child: Text(v.wifiScanning ? 'Memindai…' : 'Pindai WiFi'),
            ),
            OutlinedButton(
              onPressed: () => UiCommandWifiDisconnect().sendSignalToRust(),
              child: const Text('Putuskan WiFi'),
            ),
          ],
        ),
        for (final ap in v.aps)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(TablerIcons.wifi),
            title: Text(ap.ssid.isEmpty ? '(tersembunyi)' : ap.ssid),
            subtitle: Text('${ap.rssi} dBm · ch ${ap.channel} · ${ap.auth} · ${ap.bssid}'),
            onTap: ap.ssid.isEmpty ? null : () => _connect(context, ap.ssid),
          ),
      ],
    );
  }
}

class _BleSection extends StatelessWidget {
  const _BleSection(this.e);
  final DesktopEngine e;

  @override
  Widget build(BuildContext context) {
    final v = e.raw;
    if (v == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Advertise'),
          value: v.bleAdv,
          onChanged: (on) => UiCommandBleAdvertise(on: on).sendSignalToRust(),
        ),
        OutlinedButton(
          onPressed: v.bleScanning ? null : () => UiCommandBleScan().sendSignalToRust(),
          child: Text(v.bleScanning ? 'Memindai…' : 'Pindai Bluetooth'),
        ),
        for (final d in v.ble)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(TablerIcons.bluetooth),
            title: Text(d.name.isEmpty ? d.addr : d.name),
            subtitle: Text('${d.addr} · ${d.rssi} dBm'),
          ),
      ],
    );
  }
}
