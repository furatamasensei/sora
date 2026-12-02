import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/assistant/engine/desktop_engine.dart';
import 'package:sora/features/desktop/view/desktop_settings.dart';
import 'package:sora/src/bindings/bindings.dart';

class _Engine extends Mock implements DesktopEngine {}

UiView _ui({int corrupt = 0, String standalone = 'ok'}) => UiView(
  mics: const ['default'],
  speakers: const [],
  cameras: const [],
  pairSeq: 0,
  pairState: '',
  pairText: '',
  ports: const ['COM3'],
  port: 'COM3',
  connected: false,
  linkState: 'off',
  linkText: '',
  phoneLinked: false,
  presenceState: '',
  presenceText: '',
  presenceHint: '',
  infoText: '',
  infoHint: '',
  corrupt: corrupt,
  aiMissing: const [],
  envPath: '/x/.env',
  listen: 'idle',
  listenText: '',
  wake: 'sora',
  providers: '',
  costText: '',
  standalone: standalone,
  hasTts: false,
  speak: false,
  voice: -1,
  enrollStep: 0,
  enrollTotal: 0,
  enrollLine: '',
  chat: const [],
  camAwake: true,
  micSpeaking: false,
  micLevel: 0,
  micVoice: 0,
  micRms: 0,
  wave: const [],
  aps: const [],
  wifiScanning: false,
  wifiText: '',
  ble: const [],
  bleScanning: false,
  bleAdv: false,
  log: const [],
  notice: '',
  heard: '',
  heardId: 0,
  speakLevel: 0,
  activity: '',
  reply: '',
  micDead: '',
  micOffer: '',
);

void size(WidgetTester t, double w, double h, {double text = 1}) {
  t.view.physicalSize = Size(w, h);
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
}

Future<void> pumpSections(WidgetTester t) async {
  final e = _Engine();
  when(() => e.raw).thenReturn(_ui(corrupt: 2));
  await t.pumpWidget(
    MaterialApp(
      localizationsDelegates: flutterMaterialDelegates,
      supportedLocales: appLocales,
      locale: const Locale('id'),
      home: Scaffold(
        body: ListView(
          padding: const EdgeInsets.all(24),
          children: [UsbSection(e), AssistantSection(e), WifiSection(e), BleSection(e)],
        ),
      ),
    ),
  );
  await t.pump();
}

void main() {
  for (final (w, h) in [(360.0, 740.0), (1280.0, 800.0)]) {
    testWidgets('the computer settings sections fit ${w.toInt()} wide', (t) async {
      size(t, w, h);
      await pumpSections(t);
      expect(t.takeException(), isNull);
      expect(find.text('2 paket rusak'), findsOneWidget);
      expect(find.text('Sambungkan'), findsOneWidget);
      expect(find.text('Kamera aktif'), findsOneWidget);
      expect(find.text('Mode mandiri kacamata: ok'), findsOneWidget);
      expect(find.text('Advertise'), findsOneWidget);
      expect(find.byTooltip('Muat ulang port'), findsOneWidget);
    });
  }

  testWidgets('the computer settings sections fit a phone at the largest text size', (t) async {
    size(t, 360, 740, text: 1.6);
    await pumpSections(t);
    expect(t.takeException(), isNull);
  });
}
