import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/finance/data/fin_filter.dart';
import 'package:sora/features/finance/data/finance_repository.dart';
import 'package:sora/features/finance/data/txn.dart';
import 'package:sora/features/finance/view/finance_page.dart';

class MockRepo extends Mock implements FinanceRepository {}

void main() {
  testWidgets('opening and leaving the finance page animates without hero clashes', (t) async {
    final repo = MockRepo();
    when(() => repo.snapshot).thenReturn(const FinData());
    when(() => repo.filter).thenReturn(const FinFilter());
    when(repo.cached).thenAnswer((_) async => null);
    when(repo.fetch).thenAnswer((_) async => null);
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(
      RepositoryProvider<FinanceRepository>.value(
        value: repo,
        child: MaterialApp(
          navigatorKey: nav,
          home: Scaffold(floatingActionButton: FloatingActionButton(onPressed: () {})),
          localizationsDelegates: flutterMaterialDelegates,
          supportedLocales: appLocales,
          locale: const Locale('id'),
        ),
      ),
    );
    nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const FinancePage(demo: false)));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    nav.currentState!.pop();
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}
