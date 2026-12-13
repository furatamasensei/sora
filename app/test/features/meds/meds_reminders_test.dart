import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/meds/data/medicine.dart';
import 'package:sora/features/meds/data/meds_reminders.dart';
import 'package:sora/l10n/app_localizations.dart';

final _l10n = lookupAppLocalizations(const Locale('id'));

Medicine _med({
  DateTime? start,
  DateTime? end,
  Map<String, String> taken = const {},
}) => Medicine(
  id: 'm1',
  name: 'Amoxicillin',
  amount: 1,
  unit: 'tablet',
  slots: const [MedSlot(part: 'pagi', time: '07:00')],
  start: start ?? DateTime(2026, 12, 14),
  end: end ?? DateTime(2026, 12, 14),
  taken: taken,
);

void main() {
  test('an untaken dose rings at its time and every 15 minutes for two hours', () {
    final alerts = planMedReminders({'m1': _med()}, DateTime(2026, 12, 14, 6, 0), l10n: _l10n);

    expect(alerts, hasLength(9));
    expect(alerts.first.when, DateTime(2026, 12, 14, 7, 0));
    expect(alerts.last.when, DateTime(2026, 12, 14, 9, 0));
    expect(alerts.first.title, 'Waktunya minum obat');
    expect(alerts.first.body, 'Amoxicillin · 1 tablet');
    expect(alerts.first.payload, 'med:m1/2026-12-14/pagi');
    expect(alerts.map((a) => a.id).toSet(), hasLength(9), reason: 'one pending notification per repeat');
  });

  test('a taken dose is never said', () {
    final meds = {'m1': _med(taken: const {'2026-12-14/pagi': '07:05'})};
    expect(planMedReminders(meds, DateTime(2026, 12, 14, 6, 0), l10n: _l10n), isEmpty);
  });

  test('a snoozed dose stays quiet until the snooze ends', () {
    final key = 'm1/2026-12-14/pagi';
    final alerts = planMedReminders(
      {'m1': _med()},
      DateTime(2026, 12, 14, 6, 0),
      snoozes: {key: DateTime(2026, 12, 14, 7, 30)},
      l10n: _l10n,
    );

    expect(alerts.first.when, DateTime(2026, 12, 14, 7, 30));
    expect(alerts, hasLength(7));
  });

  test('reminders off plan nothing', () {
    final alerts = planMedReminders(
      {'m1': _med()},
      DateTime(2026, 12, 14, 6, 0),
      prefs: const MedPrefs(remind: false),
      l10n: _l10n,
    );
    expect(alerts, isEmpty);
  });

  test('repeats already past are dropped', () {
    final alerts = planMedReminders({'m1': _med()}, DateTime(2026, 12, 14, 8, 0), l10n: _l10n);
    expect(alerts.map((a) => a.when.hour * 60 + a.when.minute), [8 * 60 + 15, 8 * 60 + 30, 8 * 60 + 45, 9 * 60]);
  });

  test("a payload names the dose it is about", () {
    final parsed = medParsePayload('med:m1/2026-12-14/pagi');
    expect(parsed?.id, 'm1');
    expect(parsed?.day, DateTime(2026, 12, 14));
    expect(parsed?.part, 'pagi');
    expect(medParsePayload('debt'), isNull);
  });
}
