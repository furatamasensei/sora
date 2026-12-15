import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/finance/data/debt.dart';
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

  Future<void> show(WidgetTester t, FinData data, {bool demo = false, Size size = const Size(800, 1800), double textScale = 1}) async {
    t.view.physicalSize = size;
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
        child: MaterialApp(
          home: FinancePage(demo: demo),
          localizationsDelegates: flutterMaterialDelegates,
          supportedLocales: appLocales,
          locale: const Locale('id'),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets('the records stay on their own tab on a wide window and a phone', (t) async {
    final data = FinData(
      txns: {
        't1': Txn(type: 'in', amount: 8000000, cat: 'Gaji', at: day(0)),
        't2': Txn(type: 'out', amount: 25000, cat: 'Makan & Minum', at: day(0), merchant: 'Bakso Pak Kumis'),
      },
    );
    await show(t, data, size: const Size(1280, 800));
    expect(find.text('Arus kas'), findsOneWidget);
    // The charts' top-shops and biggest cards name the shop too; only the record list uses a ListTile.
    expect(find.widgetWithText(ListTile, 'Bakso Pak Kumis'), findsNothing, reason: 'not split beside the charts');
    await t.tap(find.widgetWithText(Tab, 'Transaksi'));
    await t.pumpAndSettle();
    expect(find.widgetWithText(ListTile, 'Bakso Pak Kumis'), findsOneWidget);
    await t.tap(find.widgetWithText(Tab, 'Ringkasan'));
    await t.pumpAndSettle();

    await show(t, data, size: const Size(360, 740), textScale: 1.6);
    expect(t.takeException(), isNull);
    expect(find.widgetWithText(ListTile, 'Bakso Pak Kumis'), findsNothing, reason: 'a phone keeps the records on their own tab');
    await t.tap(find.widgetWithText(Tab, 'Transaksi'));
    await t.pumpAndSettle();
    expect(find.widgetWithText(ListTile, 'Bakso Pak Kumis'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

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
    expect(find.bySemanticsLabel('Rp8.000.000'), findsOneWidget);
    expect(find.text('Arus kas'), findsOneWidget);
    expect(find.textContaining('lewat anggaran'), findsOneWidget);
    await t.tap(find.widgetWithText(Tab, 'Transaksi'));
    await t.pumpAndSettle();
    expect(find.text('Bakso Pak Kumis'), findsOneWidget);
    expect(find.text('-Rp25.000'), findsOneWidget, reason: 'the row only: the day chip carries no total');
  });

  testWidgets('the example data renders every card on a phone-sized screen without layout errors', (t) async {
    await show(t, const FinData(), demo: true);
    t.view.physicalSize = const Size(400, 6000);
    await t.pumpAndSettle();
    expect(find.text('Saldo berjalan'), findsNothing, reason: 'the less-used cards wait behind one button');
    await t.tap(find.text('Detail lainnya'));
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
    // the period is a menu on the floating pill beside the add button
    for (final p in ['3 bulan', 'Tahun ini']) {
      await t.tap(find.byWidgetPredicate((w) => w is MenuAnchor));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(MenuItemButton, p));
      await t.pumpAndSettle();
    }
    expect(t.takeException(), isNull);
  });

  testWidgets('the debts tab shows both totals, late ones marked, and settled ones apart', (t) async {
    final budi = Debt(
      who: 'Budi',
      dir: 'piutang',
      amount: 500000,
      at: day(10),
      due: day(1),
      pays: [Payment(id: 'p1', amount: 200000, at: day(5))],
    );
    final sinta = Debt(who: 'Sinta', dir: 'hutang', amount: 1000000, at: day(3));
    final rina = Debt(
      who: 'Rina',
      dir: 'piutang',
      amount: 50000,
      at: day(20),
      pays: [Payment(id: 'p1', amount: 50000, at: day(2))],
    );
    await show(
      t,
      FinData(debts: {'d1': budi, 'd2': sinta, 'd3': rina}, txns: {...budi.mirrors('d1'), ...sinta.mirrors('d2')}),
    );
    // no tab of their own: the debts are a section of the overview
    expect(find.widgetWithText(Tab, 'Hutang Piutang'), findsNothing);
    await t.scrollUntilVisible(find.text('Lunas (1)'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Rp300.000'), findsWidgets, reason: 'owed to you: what Budi has left');
    expect(find.text('Rp1.000.000'), findsWidgets, reason: 'you owe Sinta');
    expect(find.textContaining('terlambat'), findsOneWidget, reason: "Budi's due date has passed");
    expect(find.text('Rina'), findsNothing, reason: 'settled debts wait behind the button');
    await t.tap(find.text('Lunas (1)'));
    await t.pumpAndSettle();
    expect(find.text('Rina'), findsOneWidget);
  });
}
