// The app with Flutter Driver's extension on, for agents that test a debug run through the VM service:
// `flutter run -t test_driver/app.dart`. Release builds use lib/main.dart and never include it.
import 'package:flutter_driver/driver_extension.dart';
import 'package:sora/main.dart' as app;

Future<void> main() async {
  enableFlutterDriverExtension();
  await app.main();
}
