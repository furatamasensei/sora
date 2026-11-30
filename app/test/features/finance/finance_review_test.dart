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

void main() {
  final now = DateTime(2026, 11, 24, 10);
  setUpAll(() {
    registerFallbackValue(<String, Object?>{});
    registerFallbackValue(const FinFilter());
    registerFallbackValue(Uint8List(0));
  });

  test('a zero-amount draft adds no empty category slice', () {
    final s = FinStats.of(
      [const Txn(type: 'out', amount: 0, cat: 'Lainnya', at: '2026-11-24')],
      const FinFilter(),
      now,
    );
    expect(s.spendingByCat, isEmpty);
  });

  test('net change from a negative base points the right way', () {
    expect(FinStats.change(100000, -100000), 2.0);
  });

  test('receipt numbers as strings still parse; garbage never throws; discount lines are dropped', () {
    final t = Classifier.parseReceipt(
      '{"merchant": "A", "total": "45000", "items": [{"name": "x", "qty": "2", "price": "45000", "cat": "Belanja Harian"}, {"name": "Diskon", "price": -5000}]}',
      today: '2026-11-24',
    )!;
    expect((t.amount, t.items.length, t.items.first.qty), (45000, 1, 2));
    expect(Classifier.parseReceipt('{"total": {"x": 1}, "items": "no"}', today: '2026-11-24'), isNull);
    expect(Classifier.parseCategory('{"cat": "Hiburan", "need": "ya"}', income: false)?.need, isNull);
    final learned = Classifier.parseReceipt(
      '{"merchant": "A", "total": 10}',
      today: '2026-11-24',
      rules: {'m_a': 'Gaji'},
    )!;
    expect(learned.cat, isNot('Gaji'));
  });

  group('cubit', () {
    late MockRepo repo;
    late MockClassifier cls;
    var online = true;
    setUp(() {
      online = true;
      repo = MockRepo();
      cls = MockClassifier();
      when(() => repo.snapshot).thenReturn(const FinData());
      when(() => repo.filter).thenReturn(const FinFilter());
      when(() => repo.classifier).thenReturn(cls);
      when(() => repo.saveAll(any())).thenAnswer((_) async => online);
      when(repo.cached).thenAnswer((_) async => null);
      when(repo.fetch).thenAnswer((_) async => null);
    });

    test('a record added offline stays and is sent on the next load', () async {
      online = false;
      final c = FinanceCubit(repo, clock: () => now);
      final id = await c.add(const Txn(type: 'out', amount: 5000, cat: 'Lainnya', at: '2026-11-24'));
      expect(c.state.data.txns.containsKey(id), true);
      online = true;
      await c.load();
      final sent = verify(() => repo.saveAll(captureAny())).captured.last as Map;
      expect(sent.containsKey(id), true);
    });

    test('a receipt read offline keeps its photo and uploads it later', () async {
      online = false;
      when(() => repo.uploadReceipt(any(), any())).thenAnswer((_) async => online ? 'a9' : null);
      when(
        () => cls.readReceipt(
          any(),
          any(),
          today: any(named: 'today'),
          rules: any(named: 'rules'),
        ),
      ).thenAnswer((_) async => null);
      final c = FinanceCubit(repo, clock: () => now);
      await c.addReceipt(Uint8List(3), 'image/jpeg');
      expect(c.state.data.txns.values.single.src, 'struk');
      online = true;
      await c.load();
      expect(c.state.data.txns.values.single.att, 'a9');
    });

    test('a saved record says so once the server has it', () async {
      final c = FinanceCubit(repo, clock: () => now);
      await c.add(const Txn(type: 'out', amount: 5000, cat: 'Lainnya', at: '2026-11-24', merchant: 'Warung'));
      expect(c.state.message, 'Tersimpan: Warung Rp5.000');
      online = false;
      await c.add(const Txn(type: 'out', amount: 7000, cat: 'Lainnya', at: '2026-11-24'));
      expect(c.state.message, FinanceCubit.keptOffline);
    });

    test('a receipt says at once that it is being read, then what was saved', () async {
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
      final done = c.addReceipt(Uint8List(3), 'image/jpeg');
      await Future<void>.delayed(Duration.zero);
      expect(c.state.message, FinanceCubit.readingReceipt);
      read.complete(
        const Txn(
          type: 'out',
          amount: 42500,
          cat: 'Belanja Harian',
          at: '2026-11-25',
          merchant: 'Laskar Buah',
          src: 'struk',
        ),
      );
      await done;
      expect(c.state.message, 'Tersimpan: Laskar Buah Rp42.500');
    });

    test('a receipt reader that throws still leaves a record', () async {
      when(() => repo.uploadReceipt(any(), any())).thenAnswer((_) async => 'a1');
      when(
        () => cls.readReceipt(
          any(),
          any(),
          today: any(named: 'today'),
          rules: any(named: 'rules'),
        ),
      ).thenThrow(StateError('bad'));
      final c = FinanceCubit(repo, clock: () => now);
      await c.addReceipt(Uint8List(3), 'image/jpeg');
      expect((c.state.reading.isEmpty, c.state.data.txns.length), (true, 1));
    });

    test('example records sit among the real ones: edited on the phone only, new records saved', () async {
      when(repo.fetch).thenAnswer(
        (_) async => (
          data: FinData(
            txns: {'t9': const Txn(type: 'out', amount: 7, cat: 'Lainnya', at: '2026-11-24')},
          ),
          stale: false,
        ),
      );
      final c = FinanceCubit(repo, clock: () => now, demo: true);
      expect(c.state.data.txns.length, greaterThan(100), reason: 'shown from the first frame');
      await c.load();
      expect(c.state.data.txns.containsKey('t9'), true);
      final demoId = c.state.data.txns.keys.firstWhere((k) => k.startsWith('demo'));
      await c.update(demoId, c.state.data.txns[demoId]!.copyWith(amount: 1));
      await c.delete(c.state.data.txns.keys.lastWhere((k) => k.startsWith('demo')));
      verifyNever(() => repo.saveAll(any()));
      await c.load();
      expect(c.state.data.txns[demoId]!.amount, 1, reason: 'an edit to an example survives a reload');
      final id = await c.add(const Txn(type: 'out', amount: 5, cat: 'Lainnya', at: '2026-11-24'));
      final sent = verify(() => repo.saveAll(captureAny())).captured.single as Map;
      expect(sent.keys, [id]);
    });

    test('a failed edit undoes only itself, not a save that worked meanwhile', () async {
      final c = FinanceCubit(repo, clock: () => now);
      final a = await c.add(const Txn(type: 'out', amount: 1, cat: 'Lainnya', at: '2026-11-24'));
      final gate = Completer<bool>();
      when(() => repo.saveAll(any())).thenAnswer((_) => gate.future);
      final f = c.update(a, c.state.data.txns[a]!.copyWith(amount: 2));
      when(() => repo.saveAll(any())).thenAnswer((_) async => true);
      final b = await c.add(const Txn(type: 'out', amount: 3, cat: 'Lainnya', at: '2026-11-24'));
      gate.complete(false);
      await f;
      expect((c.state.data.txns[a]!.amount, c.state.data.txns.containsKey(b)), (1, true));
    });
  });
}
