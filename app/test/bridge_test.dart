import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:universal_ble/universal_ble.dart';
import 'package:yui_companion/features/assistant/engine/glasses_bridge.dart';

void main() {
  bleTests();
  test('isYui_by_name_or_beacon_tag', () {
    expect(isYui(BleDevice(deviceId: 'a', name: 'Yui')), true);
    // manufacturer data 0xFFFF + 'Y' (protocol BEACON_TAG), no name
    expect(
      isYui(BleDevice(deviceId: 'b', name: null, manufacturerDataList: [ManufacturerData(0xFFFF, Uint8List.fromList([0x59, 1]))])),
      true,
    );
    expect(isYui(BleDevice(deviceId: 'c', name: 'Mouse')), false);
    expect(
      isYui(BleDevice(deviceId: 'd', name: null, manufacturerDataList: [ManufacturerData(0x004C, Uint8List.fromList([0x59]))])),
      false,
    );
  });
}

/// The glasses as the Bluetooth stack sees them: one Yui beacon that connects, and records what is written.
class _FakeBle extends UniversalBlePlatform {
  static const id = 'AA:BB:CC:DD:EE:FF';
  final written = <String>[];

  @override
  Future<AvailabilityState> getBluetoothAvailabilityState() async => AvailabilityState.poweredOn;
  @override
  Future<void> startScan({ScanFilter? scanFilter, PlatformConfig? platformConfig}) async =>
      Future.microtask(() => updateScanResult(BleDevice(deviceId: id, name: 'Yui')));
  @override
  Future<void> stopScan() async {}
  @override
  Future<bool> isScanning() async => false;
  @override
  Future<void> connect(String deviceId, {bool autoConnect = false, Duration? connectionTimeout, ConnectionPlatformConfig? platformConfig}) async =>
      Future.microtask(() => updateConnection(deviceId, true));
  @override
  Future<void> disconnect(String deviceId) async => Future.microtask(() => updateConnection(deviceId, false));
  @override
  Future<List<BleService>> discoverServices(String deviceId, bool withDescriptors, {DiscoverServicesPlatformConfig? platformConfig}) async => [
    BleService(serviceUuid, [
      BleCharacteristic(rxUuid, [CharacteristicProperty.write], []),
      BleCharacteristic(txUuid, [CharacteristicProperty.notify], []),
    ]),
  ];
  @override
  Future<int> requestMtu(String deviceId, int expectedMtu) async => 247;
  @override
  Future<void> setNotifiable(String deviceId, String service, String characteristic, BleInputProperty p) async {}
  @override
  Future<void> writeValue(String deviceId, String service, String characteristic, Uint8List value, BleOutputProperty p) async =>
      written.add(String.fromCharCodes(value));
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');

  void notify(String s) => updateCharacteristicValue(id, txUuid, Uint8List.fromList(s.codeUnits), null);
}

Future<void> _until(String what, bool Function() ok) async {
  for (var i = 0; i < 200 && !ok(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(ok(), true, reason: what);
}

void bleTests() {
  test('split_line_on_one_link', () async {
    final ble = _FakeBle();
    UniversalBle.setInstance(ble);
    final b = Bridge(deviceName: 't', tools: const [], run: (_, _) async => '', log: (_) {})
      ..retry = const Duration(milliseconds: 10);
    unawaited(b.start());
    await _until('step 1', () => b.connected);
    ble.notify('{"t":"pair","s":"x",');
    ble.notify('"m":"y"}\n');
    await _until('step 2', () => b.pairStatus.value != null);
    await b.stop();
  });

  test('reconnect_keeps_one_listener', () async {
    final ble = _FakeBle();
    UniversalBle.setInstance(ble);
    var links = 0;
    final b = Bridge(deviceName: 't', tools: const [], run: (_, _) async => '', log: (l) => l.startsWith('tersambung') ? links++ : null)
      ..retry = const Duration(milliseconds: 10);
    unawaited(b.start());
    await _until('first link', () => links == 1);
    ble.updateConnection(_FakeBle.id, false); // the glasses restart (pairing success does this) or walk away
    await _until('linked again', () => links == 2 && b.connected);
    // one line split over two notifies, as a 247-byte MTU splits a camera frame
    ble.notify('{"t":"pair","s":"x",');
    ble.notify('"m":"y"}\n');
    await _until('step 6', () => b.pairStatus.value != null);
    expect(b.pairStatus.value, ('x', 'y'));
    await b.stop();
  });
}
