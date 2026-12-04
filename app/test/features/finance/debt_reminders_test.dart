import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/finance/data/debt.dart';
import 'package:sora/features/finance/data/debt_reminders.dart';

void main() {
  Debt due(String day, {int paid = 0, String dir = 'piutang'}) => Debt(
    who: 'Budi',
    dir: dir,
    amount: 300000,
    at: '2026-11-01',
    due: day,
    pays: [if (paid > 0) Payment(id: 'p1', amount: paid, at: '2026-11-02')],
  );

  test('one reminder at 08:00 on the due date, only for open debts not yet past', () {
    final now = DateTime(2026, 12, 1, 7);
    final r = planReminders({
      'a': due('2026-12-05'),
      'b': due('2026-11-30'), // past
      'c': due('2026-12-05', paid: 300000), // settled
      'd': const Debt(who: 'X', dir: 'hutang', amount: 1, at: '2026-11-01'), // no due date
    }, now);
    expect(r.length, 1);
    expect(r.single.when, DateTime(2026, 12, 5, 8));
    expect(r.single.title, 'Hari ini jatuh tempo: Budi');
    expect(r.single.body, contains('Rp300.000'));
  });

  test('due today after the morning time: not re-fired; a later due date keeps the same id', () {
    final now = DateTime(2026, 12, 1, 14, 30);
    expect(planReminders({'a': due('2026-12-01', paid: 100000, dir: 'hutang')}, now), isEmpty);
    final r = planReminders({'a': due('2026-12-09', paid: 100000, dir: 'hutang')}, now);
    expect(r.single.body, 'Sisa hutangmu ke Budi: Rp200.000.');
    expect(planReminders({'a': due('2026-12-12')}, now).single.id, r.single.id, reason: 'same debt, same notification');
  });
}
