import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/features/finance/bloc/finance_cubit.dart';
import 'package:sora/features/finance/data/debt.dart';
import 'package:sora/features/finance/data/fin_filter.dart';
import 'package:sora/features/finance/data/fin_stats.dart';
import 'package:sora/features/finance/data/finance_repository.dart';
import 'package:sora/features/finance/data/txn.dart';

class MockRepo extends Mock implements FinanceRepository {}

void main() {
  final now = DateTime(2026, 12, 1, 10);
  setUpAll(() => registerFallbackValue(<String, Object?>{}));

  test('a debt reads back as written, and what is left follows its payments', () {
    const d = Debt(
      who: 'Budi',
      dir: 'piutang',
      amount: 500000,
      at: '2026-12-01',
      due: '2026-12-15',
      pays: [Payment(id: 'p1', amount: 200000, at: '2026-12-02')],
    );
    final back = FinData.fromJson({'d1': d.toJson()}).debts['d1']!;
    expect(back, d);
    expect((back.paid, back.left, back.settled), (200000, 300000, false));
    expect(back.late('2026-12-16'), isTrue);
    expect(back.late('2026-12-15'), isFalse);
  });

  test('a loan mirrors money out and its payment money in (the other way for hutang)', () {
    const d = Debt(
      who: 'Budi',
      dir: 'piutang',
      amount: 500000,
      at: '2026-12-01',
      pays: [Payment(id: 'p1', amount: 200000, at: '2026-12-02')],
    );
    final m = d.mirrors('d1');
    expect((m['d1_0']!.type, m['d1_0']!.cat, m['d1_0']!.debt), ('out', 'Pinjaman', 'd1'));
    expect((m['d1_p1']!.type, m['d1_p1']!.amount, m['d1_p1']!.debt), ('in', 200000, 'd1/p1'));
    final h = d.copyWith(dir: 'hutang').mirrors('d1');
    expect((h['d1_0']!.type, h['d1_p1']!.type), ('in', 'out'));
  });

  test('loans are listed but never counted in totals, budgets or by category', () {
    const lunch = Txn(type: 'out', amount: 25000, cat: 'Makan & Minum', at: '2026-12-01');
    final loan = const Debt(
      who: 'Budi',
      dir: 'piutang',
      amount: 500000,
      at: '2026-12-01',
      pays: [Payment(id: 'p1', amount: 200000, at: '2026-12-01')],
    ).mirrors('d1').values;
    final s = FinStats.of([lunch, ...loan], const FinFilter(), now);
    expect((s.income, s.spending), (0, 25000));
    expect(s.spendingByCat.keys, ['Makan & Minum']);
    expect(s.shown.length, 3, reason: 'the transaction list still shows them');
  });

  group('cubit', () {
    late MockRepo repo;
    final saved = <Map<String, Object?>>[];
    setUp(() {
      saved.clear();
      repo = MockRepo();
      when(() => repo.snapshot).thenReturn(const FinData());
      when(() => repo.filter).thenReturn(const FinFilter());
      when(() => repo.saveAll(any())).thenAnswer((i) async {
        saved.add(i.positionalArguments.first as Map<String, Object?>);
        return true;
      });
    });

    test('each change is one save holding the debt and its money records; over-payment is refused', () async {
      final c = FinanceCubit(repo, clock: () => now);
      final id = await c.addDebt(const Debt(who: 'Budi', dir: 'piutang', amount: 500000, at: '2026-12-01'));
      expect(saved.single.keys, {id, '${id}_0'});
      expect(c.state.data.txns['${id}_0']!.type, 'out');

      expect(await c.payDebt(id, 600000), FinanceCubit.tooMuch(500000));
      expect(saved.length, 1, reason: 'nothing sent');

      expect(await c.payDebt(id, 200000), isNull);
      expect(c.state.data.debts[id]!.left, 300000);
      final payId = c.state.data.debts[id]!.pays.single.id;
      expect(saved.last.keys, containsAll([id, '${id}_0', '${id}_$payId']));

      await c.settleDebt(id);
      expect(c.state.data.debts[id]!.settled, isTrue);

      expect(
        await c.editDebt(id, c.state.data.debts[id]!.copyWith(amount: 100000)),
        isNotNull,
        reason: 'below what was paid',
      );

      await c.deletePayment(id, payId);
      expect(saved.last['${id}_$payId'], isNull, reason: 'its money record removed');
      expect(c.state.data.txns.containsKey('${id}_$payId'), isFalse);

      await c.deleteDebt(id);
      expect(saved.last.values.every((v) => v == null), isTrue);
      expect(c.state.data.debts, isEmpty);
      expect(c.state.data.txns, isEmpty);
      await c.close();
    });

    test('a refused save puts the debt back as it was', () async {
      when(() => repo.saveAll(any())).thenAnswer((_) async => false);
      final c = FinanceCubit(repo, clock: () => now);
      await c.addDebt(const Debt(who: 'Rina', dir: 'hutang', amount: 150000, at: '2026-12-01'));
      expect(c.state.data.debts, isEmpty);
      expect(c.state.data.txns, isEmpty);
      expect(c.state.message, FinanceCubit.saveFailed);
      await c.close();
    });
  });
}
