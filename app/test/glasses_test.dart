import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yui_companion/glasses.dart';

void main() {
  // Same values as core's qr_roundtrip_odd_password: quotes, backslash and non-ASCII survive.
  test('pairing_payload_matches_core', () {
    expect(jsonDecode(pairingPayload('Rumah 5G', 'a"b\\c é', 'K7Q2')), {'s': 'Rumah 5G', 'p': 'a"b\\c é', 'c': 'K7Q2'});
  });
}
