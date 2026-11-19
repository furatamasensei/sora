import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yui_companion/glasses.dart';

class _Feed implements PairFeed {
  @override
  final scan = ValueNotifier<(int, int, Uint8List)?>(null);
  @override
  final pairStatus = ValueNotifier<(String, String)?>(null);
}

Future<(Offset, Offset)> _layout(WidgetTester t, Size size) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: PairingPage(bridge: _Feed(), signedOut: () {})));
  return (t.getCenter(find.text('QR muncul di sini')), t.getCenter(find.text('Yang dilihat kacamata')));
}

void main() {
  // Same values as core's qr_roundtrip_odd_password: quotes, backslash and non-ASCII survive.
  test('pairing_payload_matches_core', () {
    expect(jsonDecode(pairingPayload('Rumah 5G', 'a"b\\c é', 'K7Q2')), {'s': 'Rumah 5G', 'p': 'a"b\\c é', 'c': 'K7Q2'});
  });

  testWidgets('pairing_wide_side_by_side', (t) async {
    final (qr, cam) = await _layout(t, const Size(1000, 700));
    expect(cam.dx, greaterThan(qr.dx)); // the camera view beside the QR
    expect(t.takeException(), isNull);
  });

  testWidgets('pairing_narrow_stacked', (t) async {
    final (qr, cam) = await _layout(t, const Size(400, 800));
    expect(cam.dy, greaterThan(qr.dy)); // the camera view under the QR
    expect(t.takeException(), isNull);
  });
}
