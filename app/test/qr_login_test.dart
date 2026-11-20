import 'package:flutter_test/flutter_test.dart';
import 'package:yui_companion/session.dart';

void main() {
  final code = 'a' * 43;
  test('a Sorarin login QR gives its code', () => expect(loginCodeFrom('sorarin-login:$code'), code));
  test('another QR is ignored', () => expect(loginCodeFrom('WIFI:S:x;;'), isNull));
  test('a malformed code is ignored', () => expect(loginCodeFrom('sorarin-login:../x'), isNull));
}
