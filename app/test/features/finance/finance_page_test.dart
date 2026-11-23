import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:yui_companion/features/finance/data/fin_filter.dart';
import 'package:yui_companion/features/finance/data/finance_repository.dart';
import 'package:yui_companion/features/finance/data/txn.dart';
import 'package:yui_companion/features/finance/view/finance_page.dart';

class MockRepo extends Mock implements FinanceRepository {}

void main() {
  String day(int back) {
    final d = DateTime.now().subtract(Duration(days: back));
    return '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';
  }

  Future<void> show(WidgetTester t, FinData data) async {
    t.view.physicalSize = const Size(800, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final repo = MockRepo();
    when(() => repo.snapshot).thenReturn(data);
    when(() => repo.filter).thenReturn(const FinFilter());
    when(repo.cached).thenAnswer((_) async => data);
    when(repo.fetch).thenAnswer((_) async => (data: data, stale: false));
    await t.pumpWidget(RepositoryProvider<FinanceRepository>.value(value: repo, child: const MaterialApp(home: FinancePage())));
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
          't2': Txn(type: 'out', amount: 25000, cat: 'Makan & Minum', at: day(0), merchant: 'Bakso Pak Kumis', need: false, src: 'sora'),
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
}
