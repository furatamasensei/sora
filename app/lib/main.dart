// Sora companion: keeps this phone linked to the glasses over Bluetooth and lends them the phone's abilities
// (messages, calls, alarms, music, navigation, GPS). The glasses work without it; with it they can do more. Runs as
// a foreground service so it keeps working with the screen off. On a computer the same app is the hub instead
// (features/desktop, Rust in native/hub).
import 'dart:io';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rinf/rinf.dart';
import 'package:window_manager/window_manager.dart';

import 'app/app.dart';
import 'app/services.dart';
import 'src/bindings/bindings.dart';

Future<void> main() async {
  await initializeRust(assignRustSignal);
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isAndroid) FlutterForegroundTask.initCommunicationPort();
  // Our own title bar (features/desktop) replaces the OS one.
  if (!Platform.isAndroid) WindowManager.instance.getCurrent()?.titleBarStyle = TitleBarStyle.hidden;
  runApp(SoraApp(services: await Services.create()));
}
