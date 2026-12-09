// Sora in a browser tab: the same app, text only, with her brain on the server (the chat's transport posts the turn).
// A separate entry point so the phone's and the computer's native plugins never reach this build.
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:material_ui/material_ui.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import 'app/app.dart';
import 'app/services.dart';
import 'core/config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  PaintingBinding.instance.imageCache
    ..maximumSize = 200
    ..maximumSizeBytes = 50 << 20;
  await SentryFlutter.init(
    (options) {
      options.dsn = kDebugMode ? '' : sentryDsn;
      options.tracesSampleRate = 0.1;
      options.sendDefaultPii = false;
    },
    appRunner: () async => runApp(SoraApp(services: await Services.create())),
  );
}