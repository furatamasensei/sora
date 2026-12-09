import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/ui/voice/mic_waveform.dart';

void main() {
  test('WaveformBuffer stays silent at 0, rises on mic input, shifts left, and decays on silence', () {
    final buf = WaveformBuffer(capacity: 16, sampleInterval: 0.05);

    for (var i = 0; i < 20; i++) {
      buf.step(1 / 60, 0.0);
    }
    expect(buf.bars.every((v) => v == 0.0), isTrue);

    for (var i = 0; i < 30; i++) {
      buf.step(1 / 60, 0.7);
    }
    expect(buf.bars.last, greaterThan(0.3));
    expect(buf.bars.first, lessThan(buf.bars.last), reason: 'newer bars shift in from the right');

    for (var i = 0; i < 120; i++) {
      buf.step(1 / 60, 0.0);
    }
    expect(buf.bars.last, lessThan(0.05));
  });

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
