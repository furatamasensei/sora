// The phone notification that says a task is due (specs/019-search-notifications): the same local-notification plugin
// the debts use, on its own channel. Synced whenever the to-do lists load or change, so a task Sora made elsewhere
// gets its reminder too. Android only.
import 'dart:io' show Platform;

import 'package:flutter/widgets.dart' show Locale, WidgetsBinding;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../../l10n/app_localizations.dart';
import '../../todo/data/todo_item.dart';
import 'notification_prefs.dart';

typedef TodoReminder = ({int id, DateTime when, String title, String body});

/// What to schedule at [now]: one per open task with a time still ahead, at that time; an all-day task at [morning]
/// on its day. A time already past is never said again (a reload used to re-fire it every time). Pure, so it is
/// tested without a phone.
List<TodoReminder> planTodoReminders(
  TodoLists lists,
  DateTime now, {
  AppLocalizations? l10n,
  Duration morning = const Duration(hours: 8),
}) {
  final texts = l10n ?? lookupAppLocalizations(const Locale('id'));
  final today = DateTime(now.year, now.month, now.day);
  final out = <TodoReminder>[];
  final seen = <int>{};

  void walk(List<TodoItem> items, List<String> path, String list) {
    for (final item in items) {
      final here = [...path, item.text];
      final due = item.due;
      if (due != null && !item.done) {
        final day = DateTime(due.year, due.month, due.day);
        if (!day.isBefore(today)) {
          final when = item.dueHasTime ? due : day.add(morning);
          final id = _id('$list/${here.join('/')}');
          if (when.isAfter(now) && seen.add(id)) {
            out.add((id: id, when: when, title: item.text, body: texts.todoNotificationBody(item.dueLabel)));
          }
        }
      }
      walk(item.children, here, list);
    }
  }

  for (final MapEntry(key: list, value: items) in lists.entries) {
    walk(items, const [], list);
  }
  return out;
}

/// The app's language: the one picked on this device, else the device's. Notifications are written when they are
/// scheduled, with no screen to ask.
AppLocalizations _textsNow() {
  final device = WidgetsBinding.instance.platformDispatcher.locale;
  final match = AppLocalizations.supportedLocales.firstWhere(
    (l) => l.languageCode == device.languageCode,
    orElse: () => const Locale('en'),
  );
  return lookupAppLocalizations(match);
}

/// A stable notification id from the task's list and path (positive 31-bit).
int _id(String task) => task.codeUnits.fold(17, (h, c) => (h * 31 + c) & 0x3fffffff) | 0x40000000;

/// Marks this app's to-do reminders among the phone's pending notifications.
const _payload = 'todo-item';

class TodoReminders {
  TodoReminders._();
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  // a channel's importance is fixed once made, so quiet reminders go on their own channel
  static NotificationDetails _details(AppLocalizations l10n, bool quiet) => NotificationDetails(
    android: AndroidNotificationDetails(
      quiet ? 'todo_quiet' : 'todo',
      l10n.todoNotificationChannel,
      channelDescription: l10n.todoNotificationChannelDescription,
      importance: quiet ? Importance.low : Importance.high,
      priority: quiet ? Priority.low : Priority.high,
    ),
  );

  /// The lists last synced, so a changed setting reschedules without a reload.
  static TodoLists? _last;
  static Future<void> resync() async {
    if (_last case final lists?) await sync(lists);
  }

  static Future<bool> _init() async {
    if (_ready) return true;
    if (!Platform.isAndroid) return false;
    await _plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
    );
    return _ready = true;
  }

  /// Replaces the scheduled to-do reminders with the ones [lists] call for now; failures only skip reminders.
  static Future<void> sync(TodoLists lists) async {
    _last = lists;
    try {
      if (!await _init()) return;
      for (final p in await _plugin.pendingNotificationRequests()) {
        if (p.payload == _payload) await _plugin.cancel(id: p.id);
      }
      if (!NotificationPrefs.todo) return;
      final l10n = _textsNow();
      final quiet = NotificationPrefs.quiet;
      for (final r in planTodoReminders(lists, DateTime.now(), l10n: l10n, morning: NotificationPrefs.morningOffset)) {
        await _plugin.zonedSchedule(
          id: r.id,
          title: r.title,
          body: r.body,
          payload: _payload,
          scheduledDate: tz.TZDateTime.from(r.when.toUtc(), tz.UTC),
          notificationDetails: _details(l10n, quiet),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      }
    } catch (_) {} // no notifications on this device (or not allowed): the lists still show what is due
  }
}
