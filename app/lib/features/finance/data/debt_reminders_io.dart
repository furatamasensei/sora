import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/intl.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../../core/platform.dart';
import '../../../l10n/app_localizations.dart';
import '../../reminders/data/notification_prefs.dart';
import 'debt.dart';
import 'debt_reminders.dart';

class DebtReminders {
  DebtReminders._();
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  // a channel's importance is fixed once made, so quiet reminders go on their own channel
  static NotificationDetails _details(AppLocalizations l10n, bool quiet) => NotificationDetails(
    android: AndroidNotificationDetails(
      quiet ? 'debts_quiet' : 'debts',
      l10n.financeNotificationChannel,
      channelDescription: l10n.financeNotificationChannelDescription,
      importance: quiet ? Importance.low : Importance.high,
      priority: quiet ? Priority.low : Priority.high,
    ),
  );

  /// The debts last synced, so a changed setting reschedules without a reload.
  static Map<String, Debt>? _last;
  static Future<void> resync() async {
    if (_last case final debts?) await sync(debts);
  }

  static Future<bool> _init() async {
    if (_ready) return true;
    if (!isAndroid) return false;
    await _plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
    );
    return _ready = true;
  }

  /// Replaces the scheduled debt reminders with the ones `debts` call for now; failures only skip reminders.
  static Future<void> sync(Map<String, Debt> debts) async {
    _last = debts;
    try {
      if (!await _init()) return;
      for (final p in await _plugin.pendingNotificationRequests()) {
        if (p.payload == reminderPayload) await _plugin.cancel(id: p.id);
      }
      if (!NotificationPrefs.debts) return;
      final quiet = NotificationPrefs.quiet;
      final l10n = textsNow();
      final tag = l10n.localeName;
      String money(num v) => NumberFormat.currency(locale: tag, symbol: 'Rp', decimalDigits: 0).format(v);
      for (final r in planReminders(debts, DateTime.now(), l10n: l10n, money: money, morning: NotificationPrefs.morningOffset)) {
        await _plugin.zonedSchedule(
          id: r.id,
          title: r.title,
          body: r.body,
          payload: reminderPayload,
          scheduledDate: tz.TZDateTime.from(r.when.toUtc(), tz.UTC),
          notificationDetails: _details(l10n, quiet),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      }
    } catch (_) {} // no notifications on this device (or not allowed): the list still shows due and late debts
  }
}
