import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/meds/data/med_days.dart';
import 'package:sora/features/meds/data/medicine.dart';

Medicine _med({
  String id = 'm1',
  String name = 'Amoxicillin',
  double amount = 1,
  String unit = 'tablet',
  List<MedSlot>? slots,
  DateTime? start,
  DateTime? end,
  Map<String, String> taken = const {},
}) => Medicine(
  id: id,
  name: name,
  amount: amount,
  unit: unit,
  slots: slots ?? const [MedSlot(part: 'pagi', time: '07:00')],
  start: start ?? DateTime(2026, 12, 1),
  end: end,
  taken: taken,
);

void main() {
  test('a day has each slot of every medicine on it, by time', () {
    final meds = {
      'm1': _med(
        slots: const [MedSlot(part: 'malam', time: '20:00'), MedSlot(part: 'pagi', time: '07:00')],
        end: DateTime(2026, 12, 3),
      ),
    };

    expect(dosesOn(meds, DateTime(2026, 11, 30)), isEmpty, reason: 'before the treatment starts');

    final doses = dosesOn(meds, DateTime(2026, 12, 2));
    expect(doses.map((d) => d.slot.time), ['07:00', '20:00']);
    expect(doses.first.key, 'm1/2026-12-02/pagi');
    expect(doses.first.at, DateTime(2026, 12, 2, 7, 0));

    expect(dosesOn(meds, DateTime(2026, 12, 4)), isEmpty, reason: 'after it ends');
  });

  test('a treatment with no end keeps its doses', () {
    final meds = {'m1': _med()};
    expect(dosesOn(meds, DateTime(2027, 3, 8)), hasLength(1));
  });

  test('a day is done once every dose is taken, missed only after it has passed', () {
    final meds = {'m1': _med(taken: const {'2026-12-01/pagi': '07:12'})};
    expect(dayMark(meds, DateTime(2026, 12, 1), DateTime(2026, 12, 1)), DayMark.done, reason: 'today counts');
    expect(dayMark(meds, DateTime(2026, 12, 1), DateTime(2026, 12, 2)), DayMark.done);

    // one of two doses taken: the day is not complete
    final two = {
      'm1': _med(
        slots: const [MedSlot(part: 'pagi', time: '07:00'), MedSlot(part: 'malam', time: '20:00')],
        taken: const {'2026-12-01/pagi': '07:12'},
      ),
    };
    expect(dayMark(two, DateTime(2026, 12, 1), DateTime(2026, 12, 1)), isNull, reason: 'today is never red');
    expect(dayMark(two, DateTime(2026, 12, 1), DateTime(2026, 12, 2)), DayMark.missed);

    expect(dayMark({'m1': _med()}, DateTime(2026, 12, 10), DateTime(2026, 12, 1)), isNull, reason: 'no dose that day');
  });

  test('an amount reads in quarters', () {
    expect(medAmount(0.25), '¼');
    expect(medAmount(0.5), '½');
    expect(medAmount(0.75), '¾');
    expect(medAmount(1), '1');
    expect(medAmount(1.5), '1½');
    expect(medAmount(10), '10');
  });
}
