import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/features/finance/bloc/finance_cubit.dart';
import 'package:sora/features/finance/data/classifier.dart';
import 'package:sora/features/finance/data/fin_filter.dart';
import 'package:sora/features/finance/data/fin_stats.dart';
import 'package:sora/features/finance/data/finance_repository.dart';
import 'package:sora/features/finance/data/txn.dart';

class MockRepo extends Mock implements FinanceRepository {}

class MockClassifier extends Mock implements Classifier {}

Txn out(
  int amount,
  String at, {
  String cat = 'Makan & Minum',
  String? merchant,
  bool? need,
  String? method,
  List<TxnItem> items = const [],
}) => Txn(type: 'out', amount: amount, cat: cat, at: at, merchant: merchant, need: need, method: method, items: items);

void main() {
  final now = DateTime(2026, 11, 24, 10); // a Tuesday

  test('periods and the period before', () {
    (DateTime, DateTime) r(Period p) => FinFilter(period: p).range(now);
    expect(r(Period.week), (DateTime(2026, 11, 23), DateTime(2026, 11, 24)), reason: 'weeks start on Monday');
    expect(r(Period.month), (DateTime(2026, 11, 1), DateTime(2026, 11, 24)));
    expect(r(Period.lastMonth), (DateTime(2026, 10, 1), DateTime(2026, 10, 31)));
    expect(r(Period.threeMonths), (DateTime(2026, 9, 1), DateTime(2026, 11, 24)));
    expect(const FinFilter().previous(now), (
      DateTime(2026, 10, 1),
      DateTime(2026, 10, 24),
    ), reason: 'same days last month');
    expect(const FinFilter(period: Period.lastMonth).previous(now), (DateTime(2026, 9, 1), DateTime(2026, 9, 30)));
    expect(const FinFilter(period: Period.week).previous(now), (DateTime(2026, 11, 21), DateTime(2026, 11, 22)));
    expect(
      FinFilter(period: Period.month).previous(DateTime(2026, 3, 31)).$2,
      DateTime(2026, 2, 28),
      reason: 'clamped to the shorter month',
    );
  });

  test('every filter field', () {
    final t = out(30000, '2026-11-22', merchant: 'GoFood', need: false, method: 'ewallet').copyWith(tags: ['kantor']);
    expect(const FinFilter().matches(t), true);
    expect(const FinFilter(type: 'in').matches(t), false);
    expect(const FinFilter(cats: {'Hiburan'}).matches(t), false);
    expect(const FinFilter(need: true).matches(t), false);
    expect(const FinFilter(need: false).matches(t), true);
    expect(const FinFilter(methods: {'tunai'}).matches(t), false);
    expect(const FinFilter(merchant: 'gofo').matches(t), true);
    expect(const FinFilter(maxAmount: 20000).matches(t), false);
    expect(const FinFilter(tags: {'kantor'}).matches(t), true);
    expect(const FinFilter(weekend: true).matches(t), true, reason: '22 Nov 2026 is a Sunday');
    expect(const FinFilter(sources: {'sora'}).matches(t), false);
    final f = const FinFilter(type: 'out', cats: {'a'}, need: true, weekend: false);
    expect((f.active, f.cleared().active), (4, 0));
    expect(FinFilter.fromJson(f.toJson()), f);
  });

  test('totals, change, categories split by receipt lines', () {
    final s = FinStats.of(
      [
        const Txn(type: 'in', amount: 10000000, cat: 'Gaji', at: '2026-11-01'),
        out(
          100000,
          '2026-11-02',
          items: const [
            TxnItem(name: 'beras', price: 60000, cat: 'Belanja Harian'),
            TxnItem(name: 'coklat', price: 60000, cat: 'Makan & Minum'),
          ],
        ),
        out(500000, '2026-10-05', cat: 'Hiburan'),
        const Txn(type: 'out', amount: 1, cat: 'Lainnya', at: '2026-11-03', reading: true),
      ],
      const FinFilter(),
      now,
    );
    expect((s.income, s.spending, s.net, s.prevSpending), (10000000, 100000, 9900000, 500000));
    expect(s.spendingByCat, {'Belanja Harian': 50000, 'Makan & Minum': 50000});
    expect(FinStats.change(100, 0), isNull);
    expect(FinStats.change(150, 100), 0.5);
    expect(s.savingsRate, closeTo(0.99, 0.001));
    expect(s.bucketUnit, 'day');
    expect(s.series.length, 24);
    expect(s.series[1].out, 100000);
    expect(s.weekday[0], 100000, reason: '2 Nov 2026 is a Monday');
  });

  test('empty data gives zeros and no insights that divide by zero', () {
    final s = FinStats.of(const [], const FinFilter(), now);
    expect((s.income, s.spending, s.savingsRate, s.topMerchants.length, s.recurring.length), (0, 0, null, 0, 0));
    expect(s.insights, isEmpty);
  });

  test('recurring, top merchants and insights', () {
    final all = [
      const Txn(type: 'in', amount: 5000000, cat: 'Gaji', at: '2026-11-01'),
      out(54000, '2026-09-10', cat: 'Langganan', merchant: 'Netflix'),
      out(54000, '2026-10-10', cat: 'Langganan', merchant: 'Netflix'),
      out(54000, '2026-11-10', cat: 'Langganan', merchant: 'Netflix'),
      for (var i = 1; i <= 6; i++)
        out(20000, '2026-11-${'$i'.padLeft(2, '0')}', merchant: 'Kopi Kenangan', need: false),
      out(2000000, '2026-11-15', cat: 'Belanja', merchant: 'Tokopedia', need: false),
      out(300000, '2026-11-16', cat: 'Hiburan', merchant: 'XXI'),
      out(100000, '2026-10-16', cat: 'Hiburan', merchant: 'CGV'),
    ];
    final s = FinStats.of(all, const FinFilter(), now, budgets: {'Hiburan': 200000, 'Transportasi': 500000});
    expect(s.recurring.map((r) => (r.merchant, r.amount, r.months)), [('Netflix', 54000, 3)]);
    expect(s.topMerchants.first, (name: 'Tokopedia', total: 2000000, count: 1));
    expect(s.topMerchants[2], (name: 'Kopi Kenangan', total: 120000, count: 6));
    final kinds = s.insights.map((i) => (i.kind, i.title)).toList();
    expect(kinds, contains((InsightKind.leak, '6 pengeluaran kecil, total Rp120.000')));
    expect(kinds, contains((InsightKind.leak, 'Langganan rutin Rp54.000/bulan')));
    expect(kinds, contains((InsightKind.over, 'Hiburan lewat anggaran Rp100.000')));
    expect(kinds, contains((InsightKind.maximize, 'Sisa anggaran Rp500.000')));
    expect(kinds.any((k) => k.$1 == InsightKind.maximize && k.$2.startsWith('Keinginan')), true);
    expect(rupiah(1234567), 'Rp1.234.567');
    expect((rupiahShort(1500000), rupiahShort(850000), rupiahShort(12000000)), ('1,5jt', '850rb', '12jt'));
  });

  group('cubit', () {
    late MockRepo repo;
    late MockClassifier cls;
    final saved = <Map<String, Object?>>[];
    setUp(() {
      saved.clear();
      repo = MockRepo();
      cls = MockClassifier();
      when(() => repo.snapshot).thenReturn(const FinData());
      when(() => repo.filter).thenReturn(const FinFilter());
      when(() => repo.classifier).thenReturn(cls);
      when(() => repo.saveAll(any())).thenAnswer((i) async {
        saved.add(i.positionalArguments.first as Map<String, Object?>);
        return true;
      });
      when(() => repo.saveFilter(any())).thenAnswer((_) async {});
    });
    setUpAll(() {
      registerFallbackValue(<String, Object?>{});
      registerFallbackValue(const FinFilter());
      registerFallbackValue(out(1, '2026-11-01'));
      registerFallbackValue(Uint8List(0));
    });

    test('add shows at once, then the model sorts it', () async {
      when(() => cls.classify(any(), rules: any(named: 'rules')))
          .thenAnswer((i) async => (i.positionalArguments.first as Txn).copyWith(cat: 'Hiburan'));
      final c = FinanceCubit(repo, clock: () => now);
      final id = await c.add(out(50000, '2026-11-24', cat: 'Lainnya', merchant: 'Timezone'), sort: true);
      await Future<void>.delayed(Duration.zero);
      expect(c.state.data.txns[id]!.cat, 'Hiburan');
      expect(saved.length, 2);
    });

    test('a corrected category teaches the merchant; a failed save rolls back', () async {
      final c = FinanceCubit(repo, clock: () => now);
      final id = await c.add(out(50000, '2026-11-24', cat: 'Lainnya', merchant: 'Shopee PayLater'));
      await c.update(id, c.state.data.txns[id]!.copyWith(cat: 'Cicilan & Utang'));
      expect(c.state.data.rules, {'m_shopee-paylater': 'Cicilan & Utang'});
      expect(saved.last['m_shopee-paylater'], {'rule': true, 'merchant': 'Shopee PayLater', 'cat': 'Cicilan & Utang'});
      final next = await c.add(out(70000, '2026-11-24', cat: 'Lainnya', merchant: 'shopee paylater'));
      expect(c.state.data.txns[next]!.cat, 'Cicilan & Utang', reason: 'learned');
      when(() => repo.saveAll(any())).thenAnswer((_) async => false);
      await c.delete(id);
      expect((c.state.data.txns.containsKey(id), c.state.message), (true, FinanceCubit.saveFailed));
    });

    test('a receipt shows a placeholder, then becomes a record; unreadable it is kept to complete', () async {
      final read = Completer<Txn?>();
      when(() => repo.uploadReceipt(any(), any())).thenAnswer((_) async => 'a1');
      when(
        () => cls.readReceipt(
          any(),
          any(),
          today: any(named: 'today'),
          rules: any(named: 'rules'),
        ),
      ).thenAnswer((_) => read.future);
      final c = FinanceCubit(repo, clock: () => now);
      final f = c.addReceipt(Uint8List(3), 'image/jpeg');
      await Future<void>.delayed(Duration.zero);
      expect(c.state.reading.values.single.reading, true);
      read.complete(null);
      await f;
      expect(c.state.reading, isEmpty);
      final t = c.state.data.txns.values.single;
      expect((t.src, t.att, t.amount, c.state.message), ('struk', 'a1', 0, FinanceCubit.unreadable));
    });
  });
}
