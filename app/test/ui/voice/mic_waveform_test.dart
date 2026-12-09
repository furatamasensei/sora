import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/ui/voice/mic_waveform.dart';

void main() {
  testWidgets('MicWaveform renders at requested height and paints smoothly as level changes', (t) async {
    var level = 0.0;
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        home: Scaffold(
          body: SizedBox(
            width: 240,
            child: MicWaveform(level: () => level, height: 48),
          ),
        ),
      ),
    );
    expect(find.bySemanticsLabel('Gelombang suara mikrofon'), findsOneWidget);
    expect(t.getSize(find.byType(MicWaveform)).height, 48);

    level = 0.6;
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 100));
    level = 0.0;
    await t.pump(const Duration(milliseconds: 100));
    expect(t.takeException(), isNull);
  });
}
