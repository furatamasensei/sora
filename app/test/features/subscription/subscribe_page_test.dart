import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/app/app_cubit.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/core/analytics.dart';
import 'package:sora/features/subscription/data/play_store.dart';
import 'package:sora/features/subscription/data/subscription_repository.dart';
import 'package:sora/features/subscription/view/subscribe_page.dart';

import 'subscribe_cubit_test.dart' show FakeStore, MockRepo;

class MockApp extends MockCubit<AppState> implements AppCubit {}

const _plans = [
  TierOffer(id: 'free', usd: 0, play: ''),
  TierOffer(id: 'pro', usd: 10, play: storeProductPro),
  TierOffer(id: 'max', usd: 100, play: storeProductMax),
  TierOffer(id: 'ultra', usd: 200, play: storeProductUltra),
];

PaymentOptions options({String tier = 'free', bool dodo = true, String? source}) => PaymentOptions(
  active: tier != 'free',
  source: source,
  tier: tier,
  dodo: PaymentMethod(available: dodo),
  tiers: _plans,
);

Future<void> pump(
  WidgetTester t, {
  FakeStore? store,
  String tier = 'free',
  bool withPlans = true,
  bool dodo = true,
  String? source,
  bool embedded = false,
  Size size = const Size(400, 800),
  double textScale = 1,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  final repo = MockRepo();
  when(() => repo.lastPayments).thenReturn(ValueNotifier(null));
  when(() => repo.payments()).thenAnswer((_) async => withPlans ? options(tier: tier, dodo: dodo, source: source) : null);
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
          home: SubscribePage(store: store, embedded: embedded),
        ),
      ),
    ),
  );
  await t.pump();
  await t.pump(const Duration(milliseconds: 200)); // the orb animates forever: no pumpAndSettle
}

void main() {
  testWidgets('phone: the price from Play, subscribe and restore', (t) async {
    await pump(t, store: FakeStore());
    // Play's price in the note and on the chosen plan's card
    expect(find.textContaining('Rp165.000'), findsWidgets);
    expect(
      find.byWidgetPredicate((w) => w is Image && (w.image as AssetImage).assetName.contains('plans/')),
      findsNWidgets(3),
      reason: 'a phone shows the plans too: Free, Pro, and Max/Ultra on one card',
    );
    expect(find.text('Pilih Pro'), findsOneWidget, reason: 'each card carries its own buy button');
    expect(find.text('Pulihkan pembelian'), findsOneWidget);
  });

  testWidgets('computer: no purchase here, only check again', (t) async {
    await pump(t, withPlans: false);
    expect(find.textContaining('Pilih paket'), findsOneWidget);
    expect(find.text('Cek lagi'), findsOneWidget);
    expect(find.text('Berlangganan'), findsNothing);
  });

  testWidgets('the plan cards, the current one marked, the big card switches between Max and Ultra', (t) async {
    await pump(t, tier: 'pro', embedded: true);
    // each card is named for screen readers; Max and Ultra share one card
    Finder plan(String name) => find.byWidgetPredicate((w) => w is Semantics && w.properties.label == name);
    for (final name in ['Gratis', 'Pro', 'Max']) {
      expect(plan(name), findsOneWidget, reason: name);
    }
    expect(find.text('Paket sekarang'), findsOneWidget, reason: 'only the current plan is marked');
    expect(find.text('Pilih Max'), findsOneWidget);
    // the switch names each big plan by how many times Pro's quota it carries (price ratio: 10x, 20x)
    await t.fling(find.byType(PageView), const Offset(-300, 0), 1000); // swipe to the big card
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100)); // the page settles (the orb never does: no pumpAndSettle)
    }
    await t.tap(find.text('20×'));
    await t.pump();
    expect(find.text('\$200'), findsOneWidget, reason: 'Dodo\'s USD price for Ultra');
    expect(find.text('Pilih Ultra'), findsOneWidget);
  });

  testWidgets('computer: Dodo unavailable says so instead of offering a checkout', (t) async {
    await pump(t, dodo: false);
    expect(find.text('Langganan belum bisa dibeli sekarang. Coba lagi nanti.'), findsOneWidget);
    expect(find.text('Cek lagi'), findsOneWidget);
  });

  testWidgets('a plan billed on the other platform says where to change it, with no buy button', (t) async {
    await pump(t, store: FakeStore(), tier: 'pro', source: 'dodo', embedded: true);
    expect(find.text('Paketmu dibayar lewat web. Ubah atau batalkan dari Sora di web atau komputermu.'), findsOneWidget);
    final buyable = find.byWidgetPredicate(
      (w) => w is ButtonStyleButton && w.onPressed != null && w.child is Text && ((w.child as Text).data ?? '').startsWith('Pilih'),
    );
    expect(buyable, findsNothing, reason: 'no card can buy');
  });

  testWidgets('360 dp and a large text size: the card scrolls, no overflow', (t) async {
    await pump(t, store: FakeStore(), tier: 'max', embedded: true, size: const Size(360, 740), textScale: 1.6);
    expect(t.takeException(), isNull);
  });

  testWidgets('desktop: the card keeps a readable width', (t) async {
    await pump(t, store: FakeStore(), size: const Size(1280, 800));
    expect(t.getSize(find.byType(CustomScrollView)).width, 560);
    expect(t.takeException(), isNull);
  });

  testWidgets('computer: every plan side by side, no carousel; a narrow window still browses', (t) async {
    await pump(t, embedded: true, size: const Size(1280, 1000));
    expect(t.getSize(find.byType(CustomScrollView)).width, 1040);
    expect(find.byType(PageView), findsNothing);
    for (final plan in ['Pilih Pro', 'Pilih Max']) {
      expect(find.text(plan), findsOneWidget, reason: '$plan is on screen without swiping');
    }
    expect(t.takeException(), isNull);

    await pump(t, embedded: true, size: const Size(400, 800));
    expect(find.byType(PageView), findsOneWidget);
  });
}
