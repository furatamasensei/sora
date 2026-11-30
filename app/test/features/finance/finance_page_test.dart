import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/features/finance/data/fin_filter.dart';
import 'package:sora/features/finance/data/finance_repository.dart';
import 'package:sora/features/finance/data/txn.dart';
import 'package:sora/features/finance/view/finance_page.dart';

class MockRepo extends Mock implements FinanceRepository {}

void main() {
  setUpAll(() => registerFallbackValue(const FinFilter()));
  String day(int back) {
    final d = DateTime.now().subtract(Duration(days: back));
    return '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';
  }

  Future<void> show(WidgetTester t, FinData data, {bool demo = false}) async {
    t.view.physicalSize = const Size(800, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final repo = MockRepo();
    when(() => repo.snapshot).thenReturn(data);
    when(() => repo.filter).thenReturn(const FinFilter());
    when(repo.cached).thenAnswer((_) async => data);
    when(() => repo.saveFilter(any())).thenAnswer((_) async {});
    when(repo.fetch).thenAnswer((_) async => (data: data, stale: false));
    await t.pumpWidget(
      RepositoryProvider<FinanceRepository>.value(
        value: repo,
        child: MaterialApp(home: FinancePage(demo: demo)),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets('a new account sees how to start, no loading', (t) async {
    await show(t, const FinData());
    expect(find.text('Belum ada catatan keuangan'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('the dashboard and the records show the period', (t) async {
    await show(
      t,
      FinData(
        txns: {
          't1': Txn(type: 'in', amount: 8000000, cat: 'Gaji', at: day(0)),
          't2': Txn(
            type: 'out',
            amount: 25000,
            cat: 'Makan & Minum',
            at: day(0),
            merchant: 'Bakso Pak Kumis',
            need: false,
            src: 'sora',
          ),
        },
        budgets: const {'Makan & Minum': 20000},
      ),
    );
    expect(find.text('Pemasukan'), findsWidgets);
    expect(find.text('Rp8.000.000'), findsOneWidget);
    expect(find.text('Arus kas'), findsOneWidget);
    expect(find.textContaining('lewat anggaran'), findsOneWidget);
    await t.tap(find.widgetWithText(Tab, 'Transaksi'));
    await t.pumpAndSettle();
    expect(find.text('Bakso Pak Kumis'), findsOneWidget);
    expect(find.text('-Rp25.000'), findsNWidgets(2), reason: 'the row and its day total');
  });

  testWidgets('the example data renders every card on a phone-sized screen without layout errors', (t) async {
    await show(t, const FinData(), demo: true);
    t.view.physicalSize = const Size(400, 6000);
    await t.pumpAndSettle();
    for (final title in [
      'Insight',
      'Arus kas',
      'Saldo berjalan',
      'Pengeluaran per kategori',
      'Anggaran',
      'Kebutuhan vs keinginan',
      'Kalender pengeluaran',
      'Pola hari',
      'Toko teratas',
      'Pengeluaran terbesar',
      'Tagihan & langganan rutin',
    ]) {
      expect(find.text(title), findsOneWidget, reason: title);
    }
    for (final p in ['3 bulan', 'Tahun ini']) {
      final bar = find.byWidgetPredicate((w) => w is ListView && w.scrollDirection == Axis.horizontal);
      await t.dragUntilVisible(find.text(p), bar, const Offset(-120, 0));
      await t.tap(find.text(p));
      await t.pumpAndSettle();
    }
    expect(t.takeException(), isNull);
  });
}
