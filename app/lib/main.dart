// Sora companion: keeps this phone linked to the glasses over Bluetooth and lends them the phone's abilities
// (messages, calls, alarms, music, navigation, GPS). The glasses work without it; with it they can do more. Runs as
// a foreground service so it keeps working with the screen off. On a computer the same app is the hub instead
// (features/desktop, Rust in native/hub).
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rinf/rinf.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:window_manager/window_manager.dart';

import 'app/app.dart';
import 'app/services.dart';
import 'core/config.dart';
import 'features/assistant/card/assist_card.dart';
import 'src/bindings/bindings.dart';

/// Uncaught Flutter and async errors go to Sentry (project sora-app); debug runs send nothing.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Analytics first (Android only), then Sentry wraps the rest so a failure anywhere in startup is reported too.
  if (Platform.isAndroid) await Firebase.initializeApp();
  await SentryFlutter.init(
    (options) {
      options.dsn = kDebugMode ? '' : sentryDsn;
      options.tracesSampleRate = 0.1;
      options.sendDefaultPii = false;
    },
    appRunner: () async {
      await initializeRust(assignRustSignal);
      if (Platform.isAndroid) FlutterForegroundTask.initCommunicationPort();
      // Our own title bar (features/desktop) replaces the OS one.
      if (!Platform.isAndroid) WindowManager.instance.getCurrent()?.titleBarStyle = TitleBarStyle.hidden;
      runApp(SoraApp(services: await Services.create()));
    },
  );
}

/// The assistant card's own small engine (SoraSession.kt starts it): only draws the card, no Rust, no plugins.
@pragma('vm:entry-point')
void assistCard() => runAssistCard();
