import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/assistant/bloc/engine_cubit.dart';
import 'package:sora/features/assistant/engine/capability.dart';
import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/features/settings/view/permissions_page.dart';

class MockEngineCubit extends MockCubit<EngineState> implements EngineCubit {}

class MockEngine extends Mock implements Engine {}

const _caps = [
  Capability('Mikrofon', CapState.needsPermission, 'Mendengar panggilan "Sora" dan perintahmu.'),
  Capability('Speaker', CapState.ready, 'Membacakan jawaban Sora.'),
  Capability('Kamera', CapState.absent, 'Melihat yang kamu tunjukkan.'),
];

Future<void> pump(WidgetTester t, {Size size = const Size(400, 800), double textScale = 1}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  final engine = MockEngine();
  when(() => engine.grant(any())).thenAnswer((_) async {});
  final cubit = MockEngineCubit();
  when(() => cubit.engine).thenReturn(engine);
  whenListen(cubit, const Stream<EngineState>.empty(), initialState: const EngineState(capabilities: _caps));
  await t.pumpWidget(
    BlocProvider<EngineCubit>.value(
      value: cubit,
      child: MaterialApp(
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        builder: (c, child) => withFlutterMaterial(c, child!),
        home: const PermissionsPage(),
      ),
    ),
  );
  await t.pumpAndSettle();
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
}
