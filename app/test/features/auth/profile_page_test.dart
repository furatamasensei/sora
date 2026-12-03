import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/app/app_cubit.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/auth/data/profile.dart';
import 'package:sora/features/auth/view/profile_page.dart';
import 'package:sora/features/subscription/data/subscription_repository.dart';

class MockApp extends MockCubit<AppState> implements AppCubit {}

class MockSubscription extends Mock implements SubscriptionRepository {}

Future<void> pump(
  WidgetTester t, {
  Profile? profile,
  Quota? quota = const Quota(active: true, percent: 37),
  PaymentOptions? payments,
  MockApp? app,
  Size size = const Size(800, 1600),
  double textScale = 1,
  bool viaGo = false,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  final cubit = app ?? MockApp();
  whenListen(cubit, const Stream<AppState>.empty(), initialState: AppState(profile: profile));
  when(() => cubit.signOut()).thenAnswer((_) async {});
  final repo = MockSubscription();
  when(() => repo.quota()).thenAnswer((_) async => quota);
  when(() => repo.last).thenReturn(ValueNotifier(quota)); // prefetched at launch
  when(() => repo.payments()).thenAnswer((_) async => payments);
  when(() => repo.lastPayments).thenReturn(ValueNotifier(payments));
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(body: Text('Beranda')),
      ),
      GoRoute(path: '/profile', builder: (_, _) => const ProfilePage()),
    ],
  );
  await t.pumpWidget(
    MultiRepositoryProvider(
      providers: [RepositoryProvider<SubscriptionRepository>.value(value: repo)],
      child: BlocProvider<AppCubit>.value(
        value: cubit,
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: flutterMaterialDelegates,
          supportedLocales: appLocales,
          locale: const Locale('id'),
          builder: (c, child) => withFlutterMaterial(c, child!),
        ),
      ),
    ),
  );
  // the wide window's menu panel opens pages with `go`: nothing below them to pop
  viaGo ? router.go('/profile') : router.push('/profile');
  await t.pumpAndSettle();
}

void main() {
  testWidgets('a signed-in account: name, email, subscription and its usage', (t) async {
    await pump(
      t,
      profile: const Profile('Donny', 'donny@contoh.id', null),
      quota: Quota(active: true, percent: 37, reset: DateTime(2026, 12, 31)),
    );
    expect(find.text('Donny'), findsOneWidget);
    expect(find.text('donny@contoh.id'), findsOneWidget);
    expect(find.text('Aktif'), findsOneWidget);
    expect(find.text('Pemakaian'), findsOneWidget);
    expect(find.text('37%'), findsOneWidget);
    expect(find.text('Pengaturan'), findsOneWidget);
    expect(find.text('Keluar'), findsOneWidget);
    expect(find.text('Hubungkan komputer'), findsNothing, reason: 'a computer does not pair with one');
    expect(find.text('Kelola langganan'), findsNothing, reason: 'Play manages it on the phone');
  });

  testWidgets('desktop: an active Xendit subscription offers manage and extra quota', (t) async {
    await pump(
      t,
      profile: const Profile('Donny', 'donny@contoh.id', null),
      quota: Quota(active: true, percent: 10, reset: DateTime(2027, 1, 3)),
      payments: const PaymentOptions(
        active: true,
        source: 'xendit',
        manage: true,
        xendit: PaymentMethod(available: true, priceIdr: 165000),
        dodo: PaymentMethod(available: false, priceUsd: 10),
        packs: [CreditPack(idr: 25000, usd: 1.5)],
      ),
    );
    expect(find.text('Kelola langganan'), findsOneWidget);
    expect(find.text('Tambah kuota'), findsOneWidget);
  });

  testWidgets('while the profile loads the header still shows its lines', (t) async {
    await pump(t);
    expect(find.text('Memuat profil…'), findsOneWidget);
    expect(find.text('Sebentar…'), findsOneWidget);
    expect(find.text('Pengaturan'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('an unreachable subscription says so, with no usage row', (t) async {
    await pump(t, quota: null);
    expect(find.text('Tidak bisa dimuat'), findsOneWidget);
    expect(find.text('Pemakaian'), findsNothing);
  });

  testWidgets('at a large text size the page scrolls instead of overflowing', (t) async {
    await pump(t, profile: const Profile('Donny', 'donny@contoh.id', null), textScale: 2);
    await t.drag(find.text('Donny'), const Offset(0, -400));
    await t.pumpAndSettle();
    expect(find.text('Keluar'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('a 360 dp phone at a large text size: the rows fit and scroll', (t) async {
    await pump(t, profile: const Profile('Donny', 'donny@contoh.id', null), size: const Size(360, 740), textScale: 1.6);
    await t.drag(find.text('Donny'), const Offset(0, -600));
    await t.pumpAndSettle();
    expect(find.text('Keluar'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('a desktop window: the grouped list stays at a readable width', (t) async {
    await pump(t, profile: const Profile('Donny', 'donny@contoh.id', null), size: const Size(1280, 800));
    expect(t.getSize(find.byType(ListView)).width, 640);
    expect(t.takeException(), isNull);
  });

  testWidgets('signing out asks first, then signs out and leaves the page', (t) async {
    final app = MockApp();
    await pump(t, profile: const Profile('Donny', 'donny@contoh.id', null), app: app);
    await t.tap(find.text('Keluar'));
    await t.pumpAndSettle();
    expect(find.text('Keluar dari Sora?'), findsOneWidget);
    await t.tap(find.text('Batal'));
    await t.pumpAndSettle();
    verifyNever(() => app.signOut());
    expect(find.text('Donny'), findsOneWidget);
    await t.tap(find.text('Keluar'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Keluar'));
    await t.pumpAndSettle();
    verify(() => app.signOut()).called(1);
    expect(find.text('Beranda'), findsOneWidget);
  });

  testWidgets('a wide window opens the page with go: signing out still reaches signOut', (t) async {
    final app = MockApp();
    await pump(
      t,
      profile: const Profile('Donny', 'donny@contoh.id', null),
      app: app,
      size: const Size(1280, 800),
      viaGo: true,
    );
    await t.tap(find.text('Keluar'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Keluar'));
    await t.pumpAndSettle();
    verify(() => app.signOut()).called(1);
    expect(t.takeException(), isNull);
  });
}
