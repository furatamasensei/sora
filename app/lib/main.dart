// Sora companion: keeps this phone linked to the glasses over Bluetooth and lends them the phone's abilities
// (messages, calls, alarms, music, navigation, GPS). The glasses work without it; with it they can do more. Runs as
// a foreground service so it keeps working with the screen off. On a computer the same app is the hub instead
// (features/desktop, Rust in native/hub).
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart' show PlatformDispatcher, kDebugMode;
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rinf/rinf.dart';
import 'package:window_manager/window_manager.dart';

import 'app/app.dart';
import 'app/services.dart';
import 'features/assistant/card/assist_card.dart';
import 'src/bindings/bindings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Crashlytics first (Android only; it has no desktop SDK), so a failure anywhere in startup is reported too.
  if (Platform.isAndroid) await _crashReports();
  await initializeRust(assignRustSignal);
  if (Platform.isAndroid) FlutterForegroundTask.initCommunicationPort();
  // Our own title bar (features/desktop) replaces the OS one.
  if (!Platform.isAndroid) WindowManager.instance.getCurrent()?.titleBarStyle = TitleBarStyle.hidden;
  runApp(SoraApp(services: await Services.create()));
}

/// Uncaught Flutter and async errors go to Firebase Crashlytics (project sora-516305); debug runs send nothing.
Future<void> _crashReports() async {
  await Firebase.initializeApp();
  await FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(!kDebugMode);
  FlutterError.onError = FirebaseCrashlytics.instance.recordFlutterFatalError;
  PlatformDispatcher.instance.onError = (error, stack) {
    FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
    return true;
  };
}

/// The assistant card's own small engine (SoraSession.kt starts it): only draws the card, no Rust, no plugins.
@pragma('vm:entry-point')
void assistCard() => runAssistCard();
