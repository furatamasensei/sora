import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/assistant/engine/desktop_engine.dart';
import 'package:sora/features/desktop/view/desktop_settings.dart';

class _Engine extends Mock implements DesktopEngine {}

void size(WidgetTester t, double w, double h, {double text = 1}) {
  t.view.physicalSize = Size(w, h);
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
}

Future<void> pumpSections(WidgetTester t) async {
  await t.pumpWidget(
    MaterialApp(
      localizationsDelegates: flutterMaterialDelegates,
      supportedLocales: appLocales,
      locale: const Locale('id'),
      home: Scaffold(
        body: ListView(
          padding: const EdgeInsets.all(24),
          children: [AssistantSection(_Engine())],
        ),
      ),
    ),
  );
  await t.pump();
}

void main() {
  for (final (w, h) in [(360.0, 740.0), (1280.0, 800.0)]) {
    testWidgets('the computer settings section fits ${w.toInt()} wide', (
      t,
    ) async {
      size(t, w, h);
      await pumpSections(t);
      expect(t.takeException(), isNull);
      expect(find.text('Muat ulang .env'), findsOneWidget);
    });
  }

  testWidgets(
    'the computer settings section fits a phone at the largest text size',
    (t) async {
      size(t, 360, 740, text: 1.6);
      await pumpSections(t);
      expect(t.takeException(), isNull);
    },
  );
}
