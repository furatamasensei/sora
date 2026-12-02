// Bluetooth link to the Sora glasses: finds them by their beacon, keeps a connection, offers this
// phone's tools and answers the glasses' tool calls. Newline-delimited JSON (see firmware/src/phone.rs).
// BLE via universal_ble (BSD): one code on Android, Linux (BlueZ), Windows and macOS; flutter_blue_plus 2.x needs a
// paid license for commercial use.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:universal_ble/universal_ble.dart';
import 'package:sora/features/assistant/engine/engine_texts.dart';
import 'package:sora/features/glasses/data/pair_feed.dart';

const serviceUuid = '5a1e0001-6c75-4a1d-9b2e-736f72615f68';
const rxUuid = '5a1e0002-6c75-4a1d-9b2e-736f72615f68'; // companion writes
const txUuid = '5a1e0003-6c75-4a1d-9b2e-736f72615f68'; // glasses notify

typedef ToolRunner = Future<String> Function(
  String name,
  Map<String, dynamic> args,
);

/// Owner check for the glasses (they can't run the voice model): (frames, base64 features, voiceprint
/// JSON) -> (ok, similarity or error).
typedef VoiceCheck = Future<(bool, String)> Function(int frames, String feats, String voiceprint);

/// True for the glasses' beacon: name "Sora" or manufacturer data 0xFFFF + 'Y' (see protocol BEACON_TAG).
bool isSora(BleDevice d) =>
    d.name == 'Sora' ||
    d.manufacturerDataList.any((m) => m.companyId == 0xFFFF && m.payload.isNotEmpty && m.payload[0] == 0x59);

class Bridge extends PairFeed {
  Bridge({
    required this.deviceName,
    required this.tools,
    required this.run,
    required this.log,
    this.verify,
  });

  final String deviceName;
  final List<Map<String, dynamic>> tools;
  final ToolRunner run;
  final void Function(String) log;
  final VoiceCheck? verify;

  StreamSubscription<bool>? _conn;
  StreamSubscription<Uint8List>? _notify;
  String? _dev;
  bool _linked = false;
  int _mtu = 23;
  final _buf = <int>[];
  bool _running = false;
  int _run = 0;

  /// Between looks for the glasses (shorter in tests).
  Duration retry = const Duration(seconds: 5);
  final status = StreamController<String>.broadcast();
  bool get connected => _linked;

  /// What unpaired glasses' camera sees, for aiming at the pairing QR: (width, height, 8-bit gray pixels).
  @override
  final scan = ValueNotifier<(int, int, Uint8List)?>(null);

  /// Latest pairing progress from the glasses: (state, Indonesian message). States: wifi, wifi_gagal,
  /// server, ditolak, gagal, berhasil.
  @override
  final pairStatus = ValueNotifier<(String, String)?>(null);

  /// Keeps looking for the glasses and reconnects whenever the link drops (out of range, restart).
  Future<void> start() async {
    if (_running) return;
    _running = true;
    final run = ++_run; // a stop then start while the old loop sleeps: only the newest loop keeps going
    while (_running && run == _run) {
      try {
        if (!connected) await _connectOnce();
      } catch (e) {
        log('bluetooth: $e');
        await _drop();
      }
      await Future.delayed(retry);
    }
  }

  /// Stops looking and drops the link (the computer lost its Bluetooth adapter, or the app closes).
  Future<void> stop() async {
    _running = false;
    await _drop();
  }

  Future<void> _drop() async {
    final dev = _dev;
    _linked = false;
    _dev = null;
    await _notify?.cancel();
    await _conn?.cancel();
    _notify = null;
    _conn = null;
    _buf.clear(); // half a line from the old link
    if (dev != null) {
      try {
        // bounded: a link that is already gone may never confirm the disconnect
        await UniversalBle.disconnect(dev).timeout(const Duration(seconds: 3));
      } catch (_) {} // already gone
    }
  }

  Future<void> _connectOnce() async {
    // Say why when Bluetooth can't be used (permission, switched off, no adapter).
    final st = await UniversalBle.getBluetoothAvailabilityState();
    if (st != AvailabilityState.poweredOn) {
      status.add(switch (st) {
        AvailabilityState.poweredOff => engineTexts.glassesLinkBtOff,
        AvailabilityState.unauthorized => engineTexts.glassesLinkBtDenied,
        AvailabilityState.unsupported => engineTexts.glassesLinkBtUnsupported,
        _ => engineTexts.glassesLinkBtNotReady(st.name),
      });
      return;
    }
    status.add(engineTexts.glassesLinkScanning);
    final BleDevice dev;
    final found = UniversalBle.scanStream.firstWhere(isSora).timeout(const Duration(seconds: 12));
    await UniversalBle.startScan();
    try {
      dev = await found;
    } on TimeoutException {
      status.add(engineTexts.glassesLinkNotFound);
      return;
    } finally {
      await UniversalBle.stopScan();
    }
    status.add(engineTexts.glassesLinkConnecting);
    final id = dev.deviceId;
    _dev = id;
    await UniversalBle.connect(id, timeout: const Duration(seconds: 20));
    _conn = UniversalBle.connectionStream(id).listen((up) {
      if (up) return;
      scan.value = null;
      pairStatus.value = null;
      status.add(engineTexts.glassesLinkLost);
      // drop the notify listener too: the value stream is one broadcast for every device, so a listener left
      // over doubled every chunk after the next connect and garbled each split line
      unawaited(_drop());
    });
    await UniversalBle.discoverServices(id);
    try {
      _mtu = await UniversalBle.requestMtu(id, 512);
    } catch (_) {
      _mtu = 23; // the platform keeps its own (BlueZ negotiates it by itself)
    }
    _notify = UniversalBle.characteristicValueStream(id, txUuid).listen(_onBytes, onError: (e) => log('notify: $e'));
    await UniversalBle.subscribeNotifications(id, serviceUuid, txUuid);
    _linked = true;
    await send({'t': 'hello', 'device': deviceName, 'tools': tools});
    status.add(engineTexts.glassesLinkConnected);
    log('tersambung (MTU $_mtu), ${tools.length} tools ditawarkan');
  }

  /// One JSON line, split into writes the negotiated MTU allows.
  Future<void> send(Map<String, dynamic> msg) async {
    final dev = _dev;
    if (dev == null || !_linked) return;
    final data = utf8.encode('${jsonEncode(msg)}\n');
    final n = _mtu - 3;
    for (var i = 0; i < data.length; i += n) {
      await UniversalBle.write(dev, serviceUuid, rxUuid, data.sublist(i, i + n > data.length ? data.length : i + n));
    }
  }

  void _onBytes(List<int> bytes) {
    _buf.addAll(bytes);
    var nl = _buf.indexOf(10);
    while (nl >= 0) {
      final line = utf8.decode(_buf.sublist(0, nl), allowMalformed: true);
      _buf.removeRange(0, nl + 1);
      _handle(line);
      nl = _buf.indexOf(10);
    }
  }

  Future<void> _handle(String line) async {
    Map<String, dynamic> m;
    try {
      m = jsonDecode(line) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    if (m case {'t': 'scan', 'w': int w, 'h': int h, 'px': String px}) {
      try {
        final g = base64Decode(px);
        if (g.length == w * h) scan.value = (w, h, g);
      } on FormatException {
        // a frame that lost a notify chunk on the way still parses as JSON, with broken base64: skip it
      }
      return;
    }
    if (m case {'t': 'pair', 's': String s, 'm': String msg}) {
      pairStatus.value = (s, msg);
      return;
    }
    if (m['t'] == 'voice') {
      final v = verify;
      final (ok, text) = v == null
          ? (false, engineTexts.engineVoiceUnavailable)
          : await v(m['n'] as int? ?? 0, m['f'] as String? ?? '', m['vp'] as String? ?? '');
      await send({'t': 'result', 'id': m['id'], 'ok': ok, 'text': text});
      return;
    }
    if (m['t'] != 'call') return;
    final id = m['id'];
    final name = m['name'] as String? ?? '';
    final args = (m['args'] as Map?)?.cast<String, dynamic>() ?? {};
    log('▶ $name ${jsonEncode(args)}');
    try {
      final text = await run(name, args);
      log('✔ $name: ${text.length > 80 ? '${text.substring(0, 80)}…' : text}');
      await send({'t': 'result', 'id': id, 'ok': true, 'text': text});
    } catch (e) {
      log('✖ $name: $e');
      await send({'t': 'result', 'id': id, 'ok': false, 'text': '$e'});
    }
  }

  Future<void> sendLocation(double lat, double lon) =>
      send({'t': 'loc', 'lat': lat, 'lon': lon});
}
