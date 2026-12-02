import 'dart:typed_data';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/assistant/bloc/engine_cubit.dart';
import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/features/glasses/data/pair_feed.dart';
import 'package:sora/features/home/view/syncing_page.dart';
import 'package:sora/features/home/view/widgets/enroll_view.dart';

class _Engine extends Engine {
  @override
  List<DeviceStatus> get devices => const [];
  @override
  PairFeed? get pairFeed => null;
  @override
  List<Capability> get capabilities => const [];
  @override
  Future<void> refreshPermissions() async {}
  @override
  Future<void> grant(String name) async {}
  @override
  String get blocked => '';
  @override
  bool get glassesListening => false;
  @override
  Future<void> start(String session) async {}
  @override
  bool get started => true;
  @override
  void session(String token) {}
  @override
  String get linkText => '';
  @override
  void startEnroll() {}
  @override
  void forgetVoice() {}
  @override
  void setThreshold(double v) {}
  @override
  void setSpeak(bool on) {}
  @override
  void setVoiceprint(String json) {}
  @override
  void play(Uint8List pcm) {}
  @override
  void clearNotice() {}
  @override
  List<SettingsSection> get extraSettings => const [];
}

SoraView view({int step = 0}) => SoraView(
  listen: 'awake',
  heard: '',
  heardId: 0,
  speakLevel: 0,
  micLevel: 0.3,
  userVoice: false,
  ear: true,
  enrollStep: step,
  enrollTotal: 3,
  enrollLine: step > 0 ? 'namaku Sora' : '',
  aiMissing: const [],
  aiHint: '',
  activity: '',
  reply: '',
  voice: 0.4,
  wake: 'sora',
  providers: '',
  hasTts: true,
  speak: true,
  log: const [],
  notice: '',
  signedOut: false,
);

void size(WidgetTester t, double w, double h, {double text = 1}) {
  t.view.physicalSize = Size(w, h);
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
}

Future<void> pumpPage(WidgetTester t, Widget page) async {
  await t.pumpWidget(
    BlocProvider<EngineCubit>(
      create: (_) => EngineCubit(_Engine()),
      child: MaterialApp(
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        home: page,
      ),
    ),
  );
  await t.pump();
}

void main() {
  for (final (w, h) in [(360.0, 740.0), (1280.0, 800.0)]) {
    testWidgets('syncing fits ${w.toInt()} wide', (t) async {
      size(t, w, h);
      await pumpPage(t, const SyncingPage());
      expect(t.takeException(), isNull);
      expect(find.text('Menyiapkan Sora dari akunmu…'), findsOneWidget);
    });

    testWidgets('voice setup fits ${w.toInt()} wide', (t) async {
      size(t, w, h);
      final engine = _Engine();
      await pumpPage(t, EnrollView(state: EngineState(view: view(step: 2)), engine: engine));
      expect(t.takeException(), isNull);
      expect(find.text('Rekam suara 2/3: ucapkan'), findsOneWidget);
      expect(find.text('"namaku Sora"'), findsOneWidget);
    });
  }

  testWidgets('syncing and voice setup fit a phone at the largest text size', (t) async {
    size(t, 360, 740, text: 1.6);
    await pumpPage(t, const SyncingPage());
    expect(t.takeException(), isNull);
    await pumpPage(t, EnrollView(state: EngineState(view: view(step: 2)), engine: _Engine()));
    expect(t.takeException(), isNull);
  });
}
