// Otomasi texts built from the schedule the server stores (it sends no prose).
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/l10n.dart';
import '../../data/automations_repository.dart';

String _tag(BuildContext context) => Localizations.localeOf(context).toLanguageTag();

/// 07.00 (or 7:00 AM, by language).
String automationTimeLabel(BuildContext context, int minuteOfDay) =>
    DateFormat.Hm(_tag(context)).format(DateTime(2024, 1, 1, minuteOfDay ~/ 60, minuteOfDay % 60));

/// One weekday name, short: 0 = Sunday.
String automationWeekdayLabel(BuildContext context, int weekday) =>
    DateFormat.E(_tag(context)).format(DateTime(2024, 1, 7 + weekday));

/// The schedule in words: every day at 07.00, every Mon and Fri at 17.00, day 1 of every month at 08.00.
String automationScheduleLabel(BuildContext context, AutomationSchedule s) {
  final l10n = context.l10n;
  final time = automationTimeLabel(context, s.minuteOfDay);
  return switch (s.kind) {
    AutomationKind.daily => l10n.automationsScheduleDaily(time),
    AutomationKind.weekly => l10n.automationsScheduleWeekly(
      [for (final d in s.days) automationWeekdayLabel(context, d)].join(', '),
      time,
    ),
    AutomationKind.monthly => l10n.automationsScheduleMonthly('${s.day}', time),
  };
}

/// The next run in the owner's words: Thu, 3 Dec 07:00.
String automationWhenLabel(BuildContext context, int unix) =>
    DateFormat('EEE, d MMM HH:mm', _tag(context)).format(DateTime.fromMillisecondsSinceEpoch(unix * 1000));

/// The last run's line: Done / Failed / Skipped, then the server's summary.
String? automationResultLabel(BuildContext context, Automation a) {
  final summary = a.lastSummary;
  if (summary == null || summary.isEmpty) return null;
  final l10n = context.l10n;
  return switch (a.lastStatus) {
    'failed' => l10n.automationsStatusFailed(summary),
    'skipped' => l10n.automationsStatusSkipped(summary),
    _ => l10n.automationsStatusOk(summary),
  };
}
