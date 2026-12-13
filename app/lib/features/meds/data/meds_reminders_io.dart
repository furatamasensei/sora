import 'dart:convert';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../../core/platform.dart';
import '../../../core/prefs.dart';
import '../../../l10n/app_localizations.dart';
import '../../finance/data/debt_reminders.dart' show textsNow;
import 'meds_reminders.dart';
import 'medicine.dart';

class MedsReminders {
  MedsReminders._();
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  /// Runs a notification's action. The repository owns the save, so it is told which dose and what was asked.
  static void Function(String payload, String action)? onAction;

  /// The medicines and settings last synced, so a snooze or a taken dose replans without a reload.
  static (Map<String, Medicine>, MedPrefs)? _last;
  static Future<void> resync() async {
    if (_last case (final meds, final prefs)) await sync(meds, prefs);
  }

  static const _snoozeKey = 'meds_snooze';

  /// The doses snoozed on this device, each quiet until a time (`<id>/<date>/<part>`).
  static Map<String, DateTime> get snoozes {
    final raw = readPref(_snoozeKey);
    if (raw == null || raw.isEmpty) return const {};
    try {
      final m = jsonDecode(raw);
      if (m is! Map) return const {};
      final now = DateTime.now();
      return {
        for (final e in m.entries)
          if (e.value is num) '${e.key}': DateTime.fromMillisecondsSinceEpoch((e.value as num).toInt() * 1000),
      }..removeWhere((_, until) => !until.isAfter(now));
    } catch (_) {
      return const {}; // unreadable: nothing is snoozed, so every dose is still said
    }
  }

  /// Keeps [payload]'s dose quiet until [until], and lifts the alerts already planned inside that window.
  static void snooze(String payload, DateTime until) {
    final dose = medParsePayload(payload);
    if (dose == null) return;
    final all = {...snoozes, '${dose.id}/${_day(dose.day)}/${dose.part}': until};
    writePref(_snoozeKey, jsonEncode({for (final e in all.entries) e.key: e.value.millisecondsSinceEpoch ~/ 1000}));
    resync();
  }

  static String _day(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  // a channel's importance is fixed once made
  static NotificationDetails _details(AppLocalizations l10n) => NotificationDetails(
    android: AndroidNotificationDetails(
      'meds',
      l10n.medsChannel,
      channelDescription: l10n.medsChannelDescription,
      importance: Importance.high,
      priority: Priority.high,
      actions: [
        // both open the app: the taken dose is saved and the snooze kept where the record lives
        AndroidNotificationAction('taken', l10n.medsTakenAction, showsUserInterface: true, cancelNotification: true),
        AndroidNotificationAction('snooze', l10n.medsSnoozeAction, showsUserInterface: true, cancelNotification: true),
      ],
    ),
  );

  static void _answer(NotificationResponse response) {
    final payload = response.payload;
    if (payload == null || !payload.startsWith('med:')) return;
    // a plain tap on the notification is not an answer: only its two buttons are
    onAction?.call(payload, response.actionId ?? '');
  }

  static Future<bool> _init() async {
    if (_ready) return true;
    if (!isAndroid) return false;
    await _plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
      onDidReceiveNotificationResponse: _answer,
    );
    // tapped while the app was closed: the dose is answered now, on the first load
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch != null && launch.didNotificationLaunchApp && launch.notificationResponse != null) {
      _answer(launch.notificationResponse!);
    }
    return _ready = true;
  }

  /// Replaces the scheduled dose reminders with the ones `meds` call for now; failures only skip reminders.
  static Future<void> sync(Map<String, Medicine> meds, MedPrefs prefs) async {
    _last = (meds, prefs);
    try {
      if (!await _init()) return;
      for (final p in await _plugin.pendingNotificationRequests()) {
        if (p.payload?.startsWith('med:') ?? false) await _plugin.cancel(id: p.id);
      }
      final l10n = textsNow();
      final details = _details(l10n);
      for (final a in planMedReminders(meds, DateTime.now(), snoozes: snoozes, prefs: prefs, l10n: l10n)) {
        await _plugin.zonedSchedule(
          id: a.id,
          title: a.title,
          body: a.body,
          payload: a.payload,
          scheduledDate: tz.TZDateTime.from(a.when.toUtc(), tz.UTC),
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      }
    } catch (_) {} // no notifications on this device (or not allowed): the page still lists the doses
  }
}
