// The due-date reminder (specs/006-debts US4): one phone notification on the morning a debt with money left is due.
// Synced from the debts whenever the finance data loads or changes, so a debt Sora recorded elsewhere gets its
// reminder too. Android only.
import 'dart:io' show File, Platform;

import 'package:flutter/widgets.dart' show Locale, WidgetsBinding;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/intl.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../../app/locale_cubit.dart' show appLanguages;
import '../../../l10n/app_localizations.dart';
import 'debt.dart';
import 'fin_stats.dart' show rupiah;

typedef Reminder = ({int id, DateTime when, String title, String body});

/// What to schedule at `now` (local time): one per open debt due today or later, at 08:00 that day; a debt due today
/// after 08:00 one minute from now (still today). Pure, so it is tested without a phone.
List<Reminder> planReminders(
  Map<String, Debt> debts,
  DateTime now, {
  AppLocalizations? l10n,
  String Function(num)? money,
}) {
  final texts = l10n ?? lookupAppLocalizations(const Locale('id'));
  final amount = money ?? rupiah;
  final today = DateTime(now.year, now.month, now.day);
  final out = <Reminder>[];
  for (final MapEntry(key: id, value: d) in debts.entries) {
    final due = d.due == null ? null : DateTime.tryParse(d.due!);
    if (d.settled || due == null) continue;
    final day = DateTime(due.year, due.month, due.day);
    if (day.isBefore(today)) continue;
    var when = day.add(const Duration(hours: 8));
    if (!when.isAfter(now)) when = now.add(const Duration(minutes: 1));
    out.add((
      id: _id(id),
      when: when,
      title: texts.financeReminderTitle(d.who),
      body: d.owedToMe
          ? texts.financeReminderOwedBody(d.who, amount(d.left))
          : texts.financeReminderOweBody(d.who, amount(d.left)),
    ));
  }
  return out;
}

/// The app's texts right now: the language picked on this device (in the same file [LocaleCubit] keeps), else the
/// device's. Notifications are written when they are scheduled, without a screen to ask.
AppLocalizations _textsNow() {
  try {
    final f = File('${Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? '.'}/esp32-checker/locale');
    final code = f.readAsStringSync().trim();
    if (appLanguages.containsKey(code)) return lookupAppLocalizations(Locale(code));
  } catch (_) {}
  final device = WidgetsBinding.instance.platformDispatcher.locale;
  final match = AppLocalizations.supportedLocales.firstWhere(
    (l) => l.languageCode == device.languageCode,
    orElse: () => const Locale('en'),
  );
  return lookupAppLocalizations(match);
}

/// A stable notification id from the debt id (positive 31-bit).
int _id(String debtId) => debtId.codeUnits.fold(17, (h, c) => (h * 31 + c) & 0x3fffffff);

/// Marks this app's debt reminders among the phone's pending notifications.
const _payload = 'debt';

class DebtReminders {
  DebtReminders._();
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static NotificationDetails _details(AppLocalizations l10n) => NotificationDetails(
    android: AndroidNotificationDetails(
      'debts',
      l10n.financeNotificationChannel,
      channelDescription: l10n.financeNotificationChannelDescription,
      importance: Importance.high,
      priority: Priority.high,
    ),
  );

  static Future<bool> _init() async {
    if (_ready) return true;
    if (!Platform.isAndroid) return false;
    await _plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
    );
    return _ready = true;
  }

  /// Replaces the scheduled debt reminders with the ones `debts` call for now; failures only skip reminders.
  static Future<void> sync(Map<String, Debt> debts) async {
    try {
      if (!await _init()) return;
      for (final p in await _plugin.pendingNotificationRequests()) {
        if (p.payload == _payload) await _plugin.cancel(id: p.id);
      }
      final l10n = _textsNow();
      final tag = l10n.localeName;
      String money(num v) => NumberFormat.currency(locale: tag, symbol: 'Rp', decimalDigits: 0).format(v);
      for (final r in planReminders(debts, DateTime.now(), l10n: l10n, money: money)) {
        await _plugin.zonedSchedule(
          id: r.id,
          title: r.title,
          body: r.body,
          payload: _payload,
          scheduledDate: tz.TZDateTime.from(r.when.toUtc(), tz.UTC),
          notificationDetails: _details(l10n),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      }
    } catch (_) {} // no notifications on this device (or not allowed): the list still shows due and late debts
  }
}
