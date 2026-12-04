// The due-date reminder (specs/006-debts US4): one phone notification on the morning a debt with money left is due.
// Synced from the debts whenever the finance data loads or changes, so a debt Sora recorded elsewhere gets its
// reminder too. Android only.
import '../../../core/prefs.dart';

import 'package:flutter/widgets.dart' show Locale, WidgetsBinding;

import '../../../app/locale_cubit.dart' show appLanguages;
import '../../../l10n/app_localizations.dart';
import 'debt.dart';
import 'fin_stats.dart' show rupiah;

export 'debt_reminders_platform.dart' show DebtReminders;

typedef Reminder = ({int id, DateTime when, String title, String body});

/// What to schedule at `now` (local time): one per open debt due later, at [morning] on its day. A morning already
/// past is not said again (a reload used to re-fire it every time). Pure, so it is tested without a phone.
List<Reminder> planReminders(
  Map<String, Debt> debts,
  DateTime now, {
  AppLocalizations? l10n,
  String Function(num)? money,
  Duration morning = const Duration(hours: 8),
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
    final when = day.add(morning);
    if (!when.isAfter(now)) continue;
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
AppLocalizations textsNow() {
  final code = readPref('locale');
  if (code != null && appLanguages.containsKey(code)) return lookupAppLocalizations(Locale(code));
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
const reminderPayload = 'debt';
