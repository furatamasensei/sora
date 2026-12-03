import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/core/analytics.dart';
import 'package:sora/features/subscription/data/subscription_repository.dart';
import 'package:sora/features/subscription/view/credits_page.dart';

class MockRepo extends Mock implements SubscriptionRepository {}

const options = PaymentOptions(
  active: true,
  source: 'xendit',
  manage: true,
  xendit: PaymentMethod(available: true, priceIdr: 165000),
  dodo: PaymentMethod(available: false, priceUsd: 10),
  packs: [CreditPack(idr: 25000, usd: 1.5), CreditPack(idr: 50000, usd: 3)],
);

void main() {
  testWidgets('the credits page opens with its packs, no loading shift', (t) async {
    t.view.physicalSize = const Size(400, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final repo = MockRepo();
    when(() => repo.lastPayments).thenReturn(ValueNotifier(options));
    when(() => repo.payments()).thenAnswer((_) async => options);
    when(() => repo.last).thenReturn(ValueNotifier<Quota?>(null));
    await t.pumpWidget(
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider<SubscriptionRepository>.value(value: repo),
          RepositoryProvider<Analytics>.value(value: const NoAnalytics()),
        ],
        child: MaterialApp(
          localizationsDelegates: flutterMaterialDelegates,
          supportedLocales: appLocales,
          locale: const Locale('id'),
          builder: (c, child) => withFlutterMaterial(c, child!),
          home: const CreditsPage(),
        ),
      ),
    );
    await t.pump();
    expect(find.text('Kuota tambahan'), findsOneWidget);
    expect(find.textContaining('25.000'), findsOneWidget);
    expect(find.textContaining('50.000'), findsOneWidget);
    expect(find.text('Beli dengan QRIS'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('without Xendit the page says extra quota is unavailable', (t) async {
    t.view.physicalSize = const Size(400, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final repo = MockRepo();
    final off = PaymentOptions(
      active: true,
      source: 'play',
      xendit: const PaymentMethod(available: false, priceIdr: 165000),
      dodo: const PaymentMethod(available: false, priceUsd: 10),
      packs: const [],
    );
    when(() => repo.lastPayments).thenReturn(ValueNotifier(off));
    when(() => repo.payments()).thenAnswer((_) async => off);
    when(() => repo.last).thenReturn(ValueNotifier<Quota?>(null));
    await t.pumpWidget(
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider<SubscriptionRepository>.value(value: repo),
          RepositoryProvider<Analytics>.value(value: const NoAnalytics()),
        ],
        child: MaterialApp(
          localizationsDelegates: flutterMaterialDelegates,
          supportedLocales: appLocales,
          locale: const Locale('id'),
          builder: (c, child) => withFlutterMaterial(c, child!),
          home: const CreditsPage(),
        ),
      ),
    );
    await t.pump();
    expect(find.textContaining('belum bisa dibeli'), findsOneWidget);
    expect(find.text('Beli dengan QRIS'), findsNothing);
  });
}
