// A reminder only rings with the phone's notification permission (research.md R7): ask once it is saved; a refusal
// still keeps the item, and a snackbar says the reminder will not ring.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../assistant/engine/engine.dart';

void askReminderNotification(Engine engine, ScaffoldMessengerState messenger, AppLocalizations l10n) {
  unawaited(engine.ensure(const ['Notifikasi app']).then((granted) {
    if (!granted) messenger.showSnackBar(SnackBar(content: Text(l10n.reminderNoNotifications)));
  }));
}
