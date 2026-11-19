// Bluetooth link to the Yui glasses: finds them by their beacon, keeps a connection, offers this
// phone's tools and answers the glasses' tool calls. Newline-delimited JSON (see firmware/src/phone.rs).
// BLE via flutter_reactive_ble (BSD): flutter_blue_plus 2.x needs a paid license for commercial use.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'glasses.dart' show PairFeed;

final serviceUuid = Uuid.parse('5a1e0001-6c75-4a1d-9b2e-7975695f6869');
final rxUuid = Uuid.parse(
  '5a1e0002-6c75-4a1d-9b2e-7975695f6869',
); // phone writes
final txUuid = Uuid.parse(
  '5a1e0003-6c75-4a1d-9b2e-7975695f6869',
); // glasses notify

typedef ToolRunner = Future<String> Function(
  String name,
  Map<String, dynamic> args,
);

/// Owner check for the glasses (they can't run the voice model): (frames, base64 features, voiceprint
/// JSON) -> (ok, similarity or error).
typedef VoiceCheck = Future<(bool, String)> Function(int frames, String feats, String voiceprint);

/// True for the glasses' beacon: name "Yui" or manufacturer data 0xFFFF + 'Y' (see protocol BEACON_TAG).
bool isYui(DiscoveredDevice d) {
  final m = d.manufacturerData;
  return d.name == 'Yui' ||
      (m.length >= 3 && m[0] == 0xFF && m[1] == 0xFF && m[2] == 0x59);
}

class Bridge implements PairFeed {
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

  final _ble = FlutterReactiveBle();
  StreamSubscription<ConnectionStateUpdate>? _conn;
  StreamSubscription<List<int>>? _notify;
  QualifiedCharacteristic? _rx;
  int _mtu = 23;
  final _buf = <int>[];
  bool _running = false;
  final status = StreamController<String>.broadcast();
  bool get connected => _rx != null;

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
    while (_running) {
      try {
        if (!connected) await _connectOnce();
      } catch (e) {
        log('bluetooth: $e');
        await _drop();
      }
      await Future.delayed(const Duration(seconds: 5));
    }
  }

  Future<void> _drop() async {
    _rx = null;
    await _notify?.cancel();
    await _conn?.cancel(); // cancelling the connection stream disconnects
    _notify = null;
    _conn = null;
  }

  Future<void> _connectOnce() async {
    // Scanning before the plugin reports `ready` fails with "Bluetooth disabled (code 1)" even with
    // Bluetooth on; wait for it, and say why when it isn't (permission, Bluetooth off, location off).
    final st = await _ble.statusStream
        .firstWhere((s) => s != BleStatus.unknown)
        .timeout(
          const Duration(seconds: 5),
          onTimeout: () => BleStatus.unknown,
        );
    if (st != BleStatus.ready) {
      status.add(switch (st) {
        BleStatus.poweredOff => 'Bluetooth HP mati',
        BleStatus.unauthorized => 'izin Bluetooth belum diberikan',
        BleStatus.locationServicesDisabled =>
          'lokasi HP mati (Android butuh ini untuk scan)',
        BleStatus.unsupported => 'HP tidak mendukung Bluetooth LE',
        _ => 'Bluetooth belum siap ($st)',
      });
      return;
    }
    status.add('mencari kacamata…');
    final DiscoveredDevice dev;
    try {
      dev = await _ble
          .scanForDevices(withServices: [], scanMode: ScanMode.lowLatency)
          .firstWhere(isYui)
          .timeout(const Duration(seconds: 12));
    } on TimeoutException {
      status.add('kacamata tidak terlihat');
      return;
    }
    status.add('menghubungkan…');
    final ready = Completer<void>();
    _conn = _ble
        .connectToDevice(
          id: dev.id,
          connectionTimeout: const Duration(seconds: 15),
        )
        .listen(
          (u) {
            if (u.connectionState == DeviceConnectionState.connected &&
                !ready.isCompleted)
              ready.complete();
            if (u.connectionState == DeviceConnectionState.disconnected) {
              if (!ready.isCompleted) ready.completeError('gagal terhubung');
              _rx = null;
              scan.value = null;
              pairStatus.value = null;
              status.add('terputus, mencari lagi…');
            }
          },
          onError: (e) {
            if (!ready.isCompleted) ready.completeError(e);
            _rx = null;
          },
        );
    await ready.future.timeout(const Duration(seconds: 20));
    _mtu = await _ble.requestMtu(deviceId: dev.id, mtu: 512);
    await _ble.discoverAllServices(dev.id);
    final tx = QualifiedCharacteristic(
      serviceId: serviceUuid,
      characteristicId: txUuid,
      deviceId: dev.id,
    );
    _notify = _ble
        .subscribeToCharacteristic(tx)
        .listen(_onBytes, onError: (e) => log('notify: $e'));
    _rx = QualifiedCharacteristic(
      serviceId: serviceUuid,
      characteristicId: rxUuid,
      deviceId: dev.id,
    );
    await send({'t': 'hello', 'device': deviceName, 'tools': tools});
    status.add('tersambung ke kacamata');
    log('tersambung (MTU $_mtu), ${tools.length} tools ditawarkan');
  }

  /// One JSON line, split into writes the negotiated MTU allows.
  Future<void> send(Map<String, dynamic> msg) async {
    final rx = _rx;
    if (rx == null) return;
    final data = utf8.encode('${jsonEncode(msg)}\n');
    final n = _mtu - 3;
    for (var i = 0; i < data.length; i += n) {
      await _ble.writeCharacteristicWithResponse(
        rx,
        value: data.sublist(i, i + n > data.length ? data.length : i + n),
      );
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
          ? (false, 'cek suara tidak tersedia di HP ini')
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
