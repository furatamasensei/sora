import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/subscription/data/subscription_repository.dart';
import 'package:sora/features/subscription/view/usage_row.dart';

class MockRepo extends Mock implements SubscriptionRepository {}

Future<void> pump(WidgetTester t, Quota? q) async {
  final repo = MockRepo();
  when(() => repo.quota()).thenAnswer((_) async => q);
  await t.pumpWidget(
    RepositoryProvider<SubscriptionRepository>.value(
      value: repo,
      child: MaterialApp(
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        builder: (c, child) => withFlutterMaterial(c, child!),
        home: const Scaffold(body: UsageRow()),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  testWidgets('a paid period shows only a bar and its percentage', (t) async {
    await pump(t, Quota(active: true, percent: 37, reset: DateTime(2026, 12, 31)));
    expect(find.text('Pemakaian'), findsOneWidget);
    expect(find.text('37%'), findsOneWidget);
    expect(t.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value, closeTo(0.37, 1e-9));
    expect(find.textContaining(r'$'), findsNothing);
    expect(find.textContaining('Rp'), findsNothing);
  });

  testWidgets('no paid period (team account) or no reply: no row', (t) async {
    await pump(t, const Quota(active: true, percent: 0));
    expect(find.text('Pemakaian'), findsNothing);
    await pump(t, null);
    expect(find.text('Pemakaian'), findsNothing);
  });
}
