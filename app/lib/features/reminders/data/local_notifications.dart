// The one local-notification plugin setup the to-do, debt and medicine reminders share: the plugin keeps only the
// tap handler of its last `initialize`, so a second setup without one used to drop the medicine buttons.
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../../core/platform.dart';

final localNotifications = FlutterLocalNotificationsPlugin();

/// Where a tap or a notification button goes; the medicine reminders set it.
void Function(NotificationResponse response)? onNotificationResponse;

Future<bool>? _ready;

/// Sets the plugin up once (Android only); false where there are no local notifications.
Future<bool> initLocalNotifications() => _ready ??= _init();

Future<bool> _init() async {
  if (!isAndroid) return false;
  await localNotifications.initialize(
    settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
    onDidReceiveNotificationResponse: (r) => onNotificationResponse?.call(r),
  );
  return true;
}
