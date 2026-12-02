import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/assistant/bloc/engine_cubit.dart';
import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/features/assistant/engine/engine_texts.dart';
import 'package:sora/features/settings/view/permissions_page.dart';

class MockEngineCubit extends MockCubit<EngineState> implements EngineCubit {}

class MockEngine extends Mock implements Engine {}

const _caps = [
  Capability('Mikrofon', 'Mikrofon', CapState.needsPermission, 'Mendengar panggilan "Sora" dan perintahmu.'),
  Capability('Speaker', 'Speaker', CapState.ready, 'Membacakan jawaban Sora.'),
  Capability('Kamera', 'Kamera', CapState.absent, 'Melihat yang kamu tunjukkan.'),
];

Future<MockEngine> pump(
  WidgetTester t, {
  Size size = const Size(400, 800),
  double textScale = 1,
  List<Capability> caps = _caps,
  Locale locale = const Locale('id'),
  bool viaGo = false,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  final engine = MockEngine();
  when(() => engine.grant(any())).thenAnswer((_) async {});
  final cubit = MockEngineCubit();
  when(() => cubit.engine).thenReturn(engine);
  whenListen(cubit, const Stream<EngineState>.empty(), initialState: EngineState(capabilities: caps));
  await t.pumpWidget(
    BlocProvider<EngineCubit>.value(
      value: cubit,
      child: viaGo
          ? MaterialApp.router(
              localizationsDelegates: flutterMaterialDelegates,
              supportedLocales: appLocales,
              locale: locale,
              builder: (c, child) => EngineTextsScope(child: withFlutterMaterial(c, child!)),
              routerConfig: GoRouter(
                initialLocation: '/permissions',
                routes: [
                  GoRoute(path: '/', builder: (_, _) => const Scaffold(body: Text('Beranda'))),
                  GoRoute(path: '/permissions', builder: (_, _) => const PermissionsPage()),
                ],
              ),
            )
          : MaterialApp(
              localizationsDelegates: flutterMaterialDelegates,
              supportedLocales: appLocales,
              locale: locale,
              builder: (c, child) => EngineTextsScope(child: withFlutterMaterial(c, child!)),
              home: const PermissionsPage(),
            ),
    ),
  );
  await t.pumpAndSettle();
  return engine;
}

void main() {
  testWidgets('every capability in the app language, with its state', (t) async {
    await pump(t);
    expect(find.text('Perangkat & izin'), findsOneWidget);
    expect(find.text('Mikrofon'), findsOneWidget);
    expect(find.text('Speaker'), findsOneWidget);
    expect(find.text('Kamera'), findsOneWidget);
    expect(find.text('Izinkan'), findsOneWidget);
    expect(find.text('Izinkan semua'), findsOneWidget);
    expect(find.text('Lanjut'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('a 360 dp phone at a large text size: no overflow', (t) async {
    await pump(t, size: const Size(360, 740), textScale: 1.6);
    expect(t.takeException(), isNull);
  });

  testWidgets('a desktop window: the list stays at a readable width', (t) async {
    await pump(t, size: const Size(1280, 800));
    expect(t.getSize(find.byType(ListView)).width, 640);
    expect(t.takeException(), isNull);
  });

  testWidgets('Allow all in English leaves the two system-settings screens alone', (t) async {
    // The ids are the language-free keys; the names a snapshot baked in must not matter.
    const caps = [
      Capability('Mikrofon', 'x', CapState.needsPermission, 'x'),
      Capability('Baca notifikasi (pesan)', 'Read notifications', CapState.needsPermission, 'x'),
      Capability('Tampil di atas app lain', 'Display over other apps', CapState.needsPermission, 'x'),
    ];
    final engine = await pump(t, caps: caps, locale: const Locale('en'));
    await t.tap(find.text('Allow all'));
    await t.pumpAndSettle();
    verify(() => engine.grant('Mikrofon')).called(1);
    verifyNever(() => engine.grant('Baca notifikasi (pesan)'));
    verifyNever(() => engine.grant('Tampil di atas app lain'));
  });

  testWidgets('the capability name follows the language, not the snapshot', (t) async {
    const caps = [Capability('Kamera', 'Kamera', CapState.needsPermission, 'stale')];
    await pump(t, caps: caps, locale: const Locale('en'));
    expect(find.text('Camera'), findsOneWidget);
    expect(find.text('Kamera'), findsNothing);
  });

  testWidgets('a wide window opens permissions with go: Continue returns home', (t) async {
    await pump(t, size: const Size(1280, 800), viaGo: true);
    await t.tap(find.text('Lanjut'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('Beranda'), findsOneWidget);
  });
}
