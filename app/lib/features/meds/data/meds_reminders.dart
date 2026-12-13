// A dose rings at its time and again every 15 minutes for two hours while it stays untaken (specs/045 US5, answered
// by the owner). Planned by a pure function, so it is tested without a phone; Android schedules the plan. Off when
// medication reminders are off, and quiet for a dose the owner snoozed.
import '../../../l10n/app_localizations.dart';
import '../../finance/data/debt_reminders.dart' show textsNow;
import 'med_days.dart';
import 'medicine.dart';

export 'meds_reminders_platform.dart' show MedsReminders;

/// One notification to schedule.
typedef MedAlert = ({int id, DateTime when, String payload, String title, String body});

/// How often an untaken dose is said again, and for how long.
const medRepeat = Duration(minutes: 15);
const medRepeatFor = Duration(hours: 2);

/// How far ahead doses are scheduled: Android keeps a limited number of pending alarms, so the rest is replanned on
/// every load and change (as the debt and to-do reminders do).
const medHorizon = Duration(hours: 48);

/// The notification's payload: the dose it is about.
String medPayload(String medicineId, DateTime day, String part) => 'med:$medicineId/${medDateKey(day)}/$part';

/// The dose a notification's payload names, or null for anything else.
({String id, DateTime day, String part})? medParsePayload(String? payload) {
  if (payload == null || !payload.startsWith('med:')) return null;
  final parts = payload.substring(4).split('/');
  final day = parts.length == 3 ? DateTime.tryParse(parts[1]) : null;
  return day == null ? null : (id: parts[0], day: DateTime(day.year, day.month, day.day), part: parts[2]);
}

/// The doses' alerts from [now] to two days on: each untaken dose at its time, then every 15 minutes for two hours.
/// A dose already taken is never said; one snoozed stays quiet until its snooze ends.
List<MedAlert> planMedReminders(
  Map<String, Medicine> meds,
  DateTime now, {
  Map<String, DateTime> snoozes = const {},
  MedPrefs prefs = const MedPrefs(),
  AppLocalizations? l10n,
}) {
  if (!prefs.remind) return const [];
  final texts = l10n ?? textsNow();
  final today = DateTime(now.year, now.month, now.day);
  final until = now.add(medHorizon);
  final out = <MedAlert>[];
  for (var i = 0; i <= medHorizon.inDays; i++) {
    for (final dose in dosesOn(meds, DateTime(today.year, today.month, today.day + i))) {
      if (dose.taken) continue;
      final snooze = snoozes[dose.key];
      final doseLabel = medDoseLabel(texts, dose.medicine.amount, dose.medicine.unit);
      for (var offset = Duration.zero; offset <= medRepeatFor; offset += medRepeat) {
        final when = dose.at.add(offset);
        if (!when.isAfter(now) || when.isAfter(until)) continue;
        if (snooze != null && when.isBefore(snooze)) continue;
        out.add((
          id: _id('${dose.key}#${offset.inMinutes}'),
          when: when,
          payload: medPayload(dose.medicineId, dose.date, dose.slot.part),
          title: texts.medsReminderTitle,
          body: texts.medsReminderBody(dose.medicine.name, doseLabel),
        ));
      }
    }
  }
  return out;
}

/// A stable notification id per dose and repeat (positive 31-bit, kept clear of the other kinds).
int _id(String key) => key.codeUnits.fold(17, (h, c) => (h * 31 + c) & 0x0fffffff);
