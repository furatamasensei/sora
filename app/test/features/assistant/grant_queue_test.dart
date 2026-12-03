import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sora/features/assistant/engine/phone_engine.dart' show oneAtATime;

/// Seen in a crash report: "Izinkan semua" tapped again while its loop was still asking → two overlapping requests,
/// which Android's permission_handler refuses with a PlatformException.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Completer<void> dialog;
  var open = false;

  setUp(() {
    dialog = Completer<void>();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('flutter.baseflow.com/permissions/methods'),
      (call) async {
        if (call.method != 'requestPermissions') return null;
        // the native PermissionManager's own rule
        if (open) throw PlatformException(code: 'PermissionHandler.PermissionManager', message: 'already running');
        open = true;
        await dialog.future;
        open = false;
        return {for (final p in call.arguments as List) p: 1};
      },
    );
  });

  Future<void> ask(String _) => Permission.notification.request();

  test('the plugin itself refuses an overlapping request', () async {
    final a = ask('a');
    await expectLater(ask('b'), throwsA(isA<PlatformException>()));
    dialog.complete();
    await a;
  });

  test('grants through oneAtATime wait for the one before', () async {
    final grant = oneAtATime(ask);
    final both = Future.wait([grant('Notifikasi app'), grant('Notifikasi app')]);
    await Future<void>.delayed(Duration.zero);
    dialog.complete();
    await both;
  });

  test('a failed grant does not block the next', () async {
    var calls = 0;
    final grant = oneAtATime((_) async {
      if (calls++ == 0) throw StateError('x');
    });
    await expectLater(grant('a'), throwsStateError);
    await grant('b');
    expect(calls, 2);
  });
}
