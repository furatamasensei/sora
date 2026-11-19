import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:universal_ble/universal_ble.dart';
import 'package:yui_companion/bridge.dart';

void main() {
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
