import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sora/app/week_start_cubit.dart';
import 'package:sora/app/app_cubit.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/app/locale_cubit.dart';
import 'package:sora/app/theme_cubit.dart';
import 'package:sora/features/assistant/bloc/engine_cubit.dart';
import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/features/auth/data/profile.dart';
import 'package:sora/features/memory/data/memory_repository.dart';
import 'package:sora/features/settings/view/settings_page.dart';
import 'package:sora/features/settings/view/voice_page.dart';
import 'package:sora/features/subscription/data/subscription_repository.dart';
import 'package:sora/ui/voice/voice_ring.dart';

import '../../support/memory_server.dart';

class MockApp extends MockCubit<AppState> implements AppCubit {}

class MockSubscription extends Mock implements SubscriptionRepository {}

class MockEngine extends Mock implements Engine {}

SoraView _view({double voice = -1, String providers = '', List<String> log = const []}) => SoraView(
  listen: 'idle', heard: '', heardId: 0, speakLevel: 0, micLevel: 0, userVoice: false, enrollStep: 0,
  enrollTotal: 0, enrollLine: '', aiMissing: const [], aiHint: '', activity: '', reply: '', voice: voice, wake: '',
  providers: providers, hasTts: false, speak: false, log: log, notice: '', signedOut: false,
);

/// `viaGo`: the page is the router's only route entry, as the wide window's menu panel opens it.
Future<MockEngine> pump(
  WidgetTester t, {
  Size size = const Size(400, 800),
  double textScale = 1,
  bool viaGo = false,
  SoraView? view,
  bool developerTools = false,
}) async {
  SharedPreferences.setMockInitialValues(developerTools ? {'developer_tools': true} : {});
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  final app = MockApp();
  whenListen(
    app,
    const Stream<AppState>.empty(),
    initialState: const AppState(profile: Profile('Rina', 'rina@contoh.id', null)),
  );
  final repo = MockSubscription();
  when(() => repo.quota()).thenAnswer((_) async => null);
  when(() => repo.last).thenReturn(ValueNotifier(null));
  final engine = MockEngine();
  when(() => engine.view).thenReturn(view);
  when(() => engine.ringState).thenReturn(VoiceRingState.idle);
  when(() => engine.devices).thenReturn(const []);
  when(() => engine.capabilities).thenReturn(const []);
  when(() => engine.blocked).thenReturn('');
  when(() => engine.ensureMic()).thenAnswer((_) async => true);
  when(() => engine.showHeard).thenReturn(false);
  when(() => engine.speaking).thenReturn(false);
  when(() => engine.extraSettings).thenReturn(const []);
  await t.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider<SubscriptionRepository>.value(value: repo),
        // the Memori switch on the page reads it
        RepositoryProvider(create: (_) => MemoryRepository(memoryApi(MemoryStore()))),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider<AppCubit>.value(value: app),
          BlocProvider<EngineCubit>.value(value: EngineCubit(engine)),
          BlocProvider<ThemeCubit>.value(value: ThemeCubit(read: () => null, write: (_) {})),
          BlocProvider<LocaleCubit>.value(value: LocaleCubit(read: () => null, write: (_) {})),
          BlocProvider<WeekStartCubit>.value(value: WeekStartCubit(read: () => null, write: (_) {})),
        ],
        child: viaGo
            ? MaterialApp.router(
                localizationsDelegates: flutterMaterialDelegates,
                supportedLocales: appLocales,
                locale: const Locale('id'),
                builder: (c, child) => withFlutterMaterial(c, child!),
                routerConfig: GoRouter(
                  initialLocation: '/settings',
                  routes: [
                    GoRoute(path: '/', builder: (_, _) => const Scaffold(body: Text('Beranda'))),
                    GoRoute(path: '/settings', builder: (_, _) => const SettingsPage()),
                    GoRoute(path: '/voice', builder: (_, _) => const VoicePage()),
                  ],
                ),
              )
            : MaterialApp(
                localizationsDelegates: flutterMaterialDelegates,
                supportedLocales: appLocales,
                locale: const Locale('id'),
                builder: (c, child) => withFlutterMaterial(c, child!),
                home: const SettingsPage(),
              ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return engine;
}

void main() {
  testWidgets('the grouped rows, in Indonesian', (t) async {
    await pump(t);
    expect(find.text('Pengaturan'), findsOneWidget);
    expect(find.text('Rina'), findsOneWidget);
    // no eyebrows over the groups: the rows say what they are
    for (final eyebrow in ['Asisten', 'Perangkat', 'Tampilan']) {
      expect(find.text(eyebrow), findsNothing);
    }
    // further down the list now that archive and Memori rows sit above it
    await t.scrollUntilVisible(find.text('Bahasa'), 300);
    expect(find.text('Bahasa'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('developer rows are hidden until Developer tools is on, and change at once', (t) async {
    await pump(t, view: _view(voice: 0.4, providers: 'OpenRouter: gpt', log: ['engine start']));
    expect(find.text('Lanjutan'), findsNothing);
    await t.scrollUntilVisible(find.text('Alat pengembang'), 300);
    expect(find.text('Lanjutan'), findsNothing);
    await t.ensureVisible(find.text('Alat pengembang'));
    await t.pumpAndSettle();
    await t.tap(find.text('Alat pengembang'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Lanjutan'), 300);
    expect(find.text('Lanjutan'), findsOneWidget);
    await t.scrollUntilVisible(find.text('Alat pengembang'), -300);
    await t.ensureVisible(find.text('Alat pengembang'));
    await t.pumpAndSettle();
    await t.tap(find.text('Alat pengembang'));
    await t.pumpAndSettle();
    expect(find.text('Lanjutan'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('a device that already turned Developer tools on opens with the advanced rows', (t) async {
    await pump(t, view: _view(voice: 0.4), developerTools: true);
    await t.scrollUntilVisible(find.text('Lanjutan'), 300);
    expect(find.text('Lanjutan'), findsOneWidget);
    expect(find.text('Alat pengembang'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('a 360 dp phone at a large text size: the list scrolls, no overflow', (t) async {
    await pump(t, size: const Size(360, 740), textScale: 1.6);
    expect(t.takeException(), isNull);
    await t.drag(find.byType(ListView), const Offset(0, -600));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testWidgets('a desktop window: the grouped list stays at a readable width', (t) async {
    await pump(t, size: const Size(1280, 800));
    expect(t.getSize(find.byType(ListView)).width, 640);
    expect(t.takeException(), isNull);
  });

  testWidgets('the owner\'s voice has its own page: recording starts enrolling and returns home', (t) async {
    final engine = await pump(t, size: const Size(1280, 800), viaGo: true, view: _view());
    expect(find.text('Rekam suara'), findsNothing, reason: 'the actions live on the voice page');
    await t.tap(find.text('Suara pemilik'));
    await t.pumpAndSettle();
    expect(find.textContaining('Sora mengenali suaramu'), findsOneWidget);
    await t.tap(find.text('Rekam suara'));
    await t.pumpAndSettle();
    verify(() => engine.startEnroll()).called(1);
    expect(t.takeException(), isNull);
    expect(find.text('Beranda'), findsOneWidget);
  });
}
