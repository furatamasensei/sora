import 'dart:typed_data';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/app/app_cubit.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/core/analytics.dart';
import 'package:sora/features/assistant/bloc/engine_cubit.dart';
import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/features/onboarding/view/onboarding_page.dart';
import 'package:sora/ui/voice/voice_ring.dart';

class MockApp extends MockCubit<AppState> implements AppCubit {}

class MockEngine extends Mock implements Engine {}

/// An engine on a computer: no permission is missing, so onboarding starts at its welcome step.
MockEngine _engine() {
  final e = MockEngine();
  when(() => e.view).thenReturn(null);
  when(() => e.ringState).thenReturn(VoiceRingState.idle);
  when(() => e.devices).thenReturn(const []);
  when(() => e.capabilities).thenReturn(const []);
  when(() => e.blocked).thenReturn('');
  when(() => e.glassesListening).thenReturn(false);
  when(() => e.showHeard).thenReturn(false);
  when(() => e.speaking).thenReturn(false);
  when(() => e.linkText).thenReturn('');
  when(() => e.setupSteps).thenReturn(const []);
  when(() => e.permissions).thenReturn(const {});
  when(() => e.voiceBlocked).thenReturn('');
  when(() => e.voiceLevel()).thenReturn(0);
  when(() => e.play(any())).thenReturn(null);
  return e;
}

Future<void> pump(WidgetTester t, {Size size = const Size(400, 800), double textScale = 1}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  final app = MockApp();
  whenListen(
    app,
    const Stream<AppState>.empty(),
    initialState: const AppState(phase: AppPhase.onboarding, session: 's'),
  );
  await t.pumpWidget(
    RepositoryProvider<Analytics>.value(
      value: const NoAnalytics(),
      child: BlocProvider<AppCubit>.value(
        value: app,
        child: BlocProvider<EngineCubit>.value(
          value: EngineCubit(_engine()),
          child: MaterialApp(
            localizationsDelegates: flutterMaterialDelegates,
            supportedLocales: appLocales,
            locale: const Locale('id'),
            builder: (c, child) => withFlutterMaterial(c, child!),
            home: const Onboarding(),
          ),
        ),
      ),
    ),
  );
  await t.pump();
  // the welcome clip (a real asset) is timed out, not played: nothing waits on it afterwards
  await t.pump(const Duration(seconds: 10));
}

void main() {
  setUpAll(() => registerFallbackValue(Uint8List(0)));

  testWidgets('the welcome step in Indonesian', (t) async {
    await pump(t);
    expect(find.text('Hai, aku Sora'), findsOneWidget);
    expect(find.text('Mulai'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('a 360 dp phone at a large text size: no overflow', (t) async {
    await pump(t, size: const Size(360, 740), textScale: 1.6);
    expect(find.text('Hai, aku Sora'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('a desktop window: the steps stay in a 480 dp card', (t) async {
    await pump(t, size: const Size(1280, 800));
    expect(
      find.byWidgetPredicate((w) => w is ConstrainedBox && w.constraints.maxWidth == 480),
      findsOneWidget,
    );
    expect(t.takeException(), isNull);
  });
}
