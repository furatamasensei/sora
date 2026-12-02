import 'dart:async';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

/// Every test starts on an Indonesian phone, so the app and the tests read the same language.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized().platformDispatcher
    ..localeTestValue = const Locale('id')
    ..localesTestValue = const <Locale>[Locale('id')];
  await testMain();
}
