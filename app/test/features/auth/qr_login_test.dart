import 'package:flutter_test/flutter_test.dart';
import 'package:yui_companion/features/auth/bloc/scan_login_cubit.dart';
import 'package:yui_companion/features/auth/data/auth_repository.dart';

void main() {
  final code = 'a' * 43;
  test('a Sorarin login QR gives its code', () => expect(loginCodeFrom('sorarin-login:$code'), code));
  test('another QR is ignored', () => expect(loginCodeFrom('WIFI:S:x;;'), isNull));
  test('a malformed code is ignored', () => expect(loginCodeFrom('sorarin-login:../x'), isNull));

  test('the phone does not retry a code that failed', () {
    final gate = ScanGate();
    expect(gate.take(['sorarin-login:$code']), code);
    expect(gate.take(['sorarin-login:$code']), isNull, reason: 'busy with it');
    gate.failed(code);
    expect(gate.take(['sorarin-login:$code']), isNull, reason: 'same QR still in front of the camera');
    final next = 'b' * 43;
    expect(gate.take(['WIFI:S:x;;', 'sorarin-login:$next']), next, reason: 'a new code is tried');
  });
}
