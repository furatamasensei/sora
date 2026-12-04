import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/app/app_cubit.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/core/analytics.dart';
import 'package:sora/features/subscription/data/subscription_repository.dart';
import 'package:sora/features/subscription/view/subscribe_page.dart';

import 'subscribe_cubit_test.dart' show FakeStore, MockRepo;

class MockApp extends MockCubit<AppState> implements AppCubit {}

Future<void> pump(
  WidgetTester t, {
  FakeStore? store,
  Size size = const Size(400, 800),
  double textScale = 1,
  bool noProviders = false,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  final repo = MockRepo();
  when(() => repo.quota()).thenAnswer((_) async => const Quota(active: false, percent: 0));
  when(() => repo.lastPayments).thenReturn(ValueNotifier<PaymentOptions?>(null));
  when(() => repo.payments()).thenAnswer(
    (_) async => noProviders
        ? const PaymentOptions(active: false, source: null, xendit: PaymentMethod(available: false), dodo: PaymentMethod(available: false), packs: [])
        : null,
  );
  await t.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider<SubscriptionRepository>.value(value: repo),
        RepositoryProvider<Analytics>.value(value: const NoAnalytics()),
      ],
      child: BlocProvider<AppCubit>.value(
        value: MockApp(),
        child: MaterialApp(
          localizationsDelegates: flutterMaterialDelegates,
          supportedLocales: appLocales,
          locale: const Locale('id'),
          builder: (c, child) => withFlutterMaterial(c, child!),
          home: SubscribePage(store: store),
        ),
      ),
    ),
  );
  await t.pump();
  await t.pump(const Duration(milliseconds: 100)); // the orb animates forever: no pumpAndSettle
}

void main() {
  testWidgets('phone: the price from Play, subscribe and restore', (t) async {
    await pump(t, store: FakeStore());
    expect(find.textContaining('Rp165.000'), findsOneWidget);
    expect(find.text('Berlangganan'), findsOneWidget);
    expect(find.text('Pulihkan pembelian'), findsOneWidget);
  });

  testWidgets('computer with no payment provider open: says so, only check again', (t) async {
    await pump(t, noProviders: true);
    expect(find.text('Langganan belum bisa dibeli sekarang. Coba lagi nanti.'), findsOneWidget);
    expect(find.text('Cek lagi'), findsOneWidget);
    expect(find.text('Berlangganan'), findsNothing);
  });

  testWidgets('360 dp and a large text size: the card scrolls, no overflow', (t) async {
    await pump(t, store: FakeStore(), size: const Size(360, 740), textScale: 1.6);
    expect(t.takeException(), isNull);
  });

  testWidgets('desktop: the card keeps a readable width', (t) async {
    await pump(t, store: FakeStore(), size: const Size(1280, 800));
    expect(t.getSize(find.byType(CustomScrollView)).width, 480);
    expect(t.takeException(), isNull);
  });
}
