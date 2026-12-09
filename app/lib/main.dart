// Sora companion: the assistant on this phone, with the phone's abilities (messages, calls, alarms, music,
// navigation, GPS). Runs as a foreground service so it keeps working with the screen off. On a computer the same
// app is the hub instead (features/desktop, Rust in native/hub).
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:window_manager/window_manager.dart';

import 'app/app.dart';
import 'core/network/debug_http.dart';
import 'core/widgets/debug_panel.dart';
import 'app/services.dart';
import 'core/config.dart';
import 'features/assistant/card/assist_card.dart';

/// Uncaught Flutter and async errors go to Sentry (project sora-app); debug runs send nothing.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  PaintingBinding.instance.imageCache
    ..maximumSize = 200
    ..maximumSizeBytes = 50 << 20;
  captureDebugPrint();
  installDebugHttpLogging();
  // Analytics starts now and Sentry alongside it (they were awaited one after the other before the first frame, 1.7 s
  // cold start); the services wait for analytics inside Sentry's runner, so a failure there is reported too.
  final analytics = Platform.isAndroid ? Firebase.initializeApp() : Future<void>.value();
  await SentryFlutter.init(
    (options) {
      options.dsn = kDebugMode ? '' : sentryDsn;
      options.tracesSampleRate = 0.1;
      options.sendDefaultPii = false;
    },
    appRunner: () async {
      if (Platform.isAndroid) FlutterForegroundTask.initCommunicationPort();
      // Our own title bar (features/desktop) replaces the OS one.
      if (!Platform.isAndroid) WindowManager.instance.getCurrent()?.titleBarStyle = TitleBarStyle.hidden;
      await analytics;
      runApp(SoraApp(services: await Services.create()));
    },
  );
}

/// The assistant card's own small engine (SoraSession.kt starts it): only draws the card, no Rust, no plugins.
@pragma('vm:entry-point')
void assistCard() => runAssistCard();
