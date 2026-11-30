// The due-date reminder (specs/006-debts US4): one phone notification on the morning a debt with money left is due.
// Synced from the debts whenever the finance data loads or changes, so a debt Sora recorded elsewhere gets its
// reminder too. Android only.
import 'dart:io' show Platform;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import 'debt.dart';
import 'fin_stats.dart' show rupiah;

typedef Reminder = ({int id, DateTime when, String title, String body});

/// What to schedule at `now` (local time): one per open debt due today or later, at 08:00 that day; a debt due today
/// after 08:00 one minute from now (still today). Pure, so it is tested without a phone.
List<Reminder> planReminders(Map<String, Debt> debts, DateTime now) {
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
      title: 'Hari ini jatuh tempo: ${d.who}',
      body: d.owedToMe
          ? '${d.who} masih berhutang ${rupiah(d.left)} ke kamu.'
          : 'Sisa hutangmu ke ${d.who}: ${rupiah(d.left)}.',
    ));
  }
  return out;
}

/// A stable notification id from the debt id (positive 31-bit).
int _id(String debtId) => debtId.codeUnits.fold(17, (h, c) => (h * 31 + c) & 0x3fffffff);

/// Marks this app's debt reminders among the phone's pending notifications.
const _payload = 'debt';

class DebtReminders {
  DebtReminders._();
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'debts',
      'Hutang piutang',
      channelDescription: 'Pengingat jatuh tempo hutang dan piutang',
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
      for (final r in planReminders(debts, DateTime.now())) {
        await _plugin.zonedSchedule(
          id: r.id,
          title: r.title,
          body: r.body,
          payload: _payload,
          scheduledDate: tz.TZDateTime.from(r.when.toUtc(), tz.UTC),
          notificationDetails: _details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      }
    } catch (_) {} // no notifications on this device (or not allowed): the list still shows due and late debts
  }
}
