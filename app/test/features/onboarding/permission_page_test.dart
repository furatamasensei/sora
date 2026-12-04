import 'dart:typed_data';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/assistant/bloc/engine_cubit.dart';
import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/features/assistant/engine/engine_texts.dart';
import 'package:sora/features/onboarding/view/permission_page.dart';
import 'package:sora/l10n/l10n.dart';

class _FakeEngine extends Engine {
  _FakeEngine({this.refused = false});

  /// The OS will not ask again.
  final bool refused;

  @override
  List<DeviceStatus> get devices => const [];
  @override
  List<Capability> get capabilities => [capability('Mikrofon', granted: false)];
  @override
  Future<void> refreshPermissions() async {}
  @override
  Future<void> grant(String name) async {}
  @override
  Future<bool> deniedForGood(String name) async => refused;
  @override
  String get blocked => '';
  @override
  Future<void> start(String session) async {}
  @override
  bool get started => true;
  @override
  void session(String token) {}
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

Future<void> pump(WidgetTester t, Engine engine) async {
  await t.pumpWidget(
    BlocProvider<EngineCubit>.value(
      value: EngineCubit(engine),
      child: MaterialApp(
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        builder: (c, child) => withFlutterMaterial(c, child!),
        home: const PermissionPage(keys: ['Mikrofon']),
      ),
    ),
  );
  await t.pump();
  // the permission's clip (a real asset) plays out; nothing waits on it afterwards
  await t.pump(const Duration(seconds: 10));
}

void main() {
  setUp(() => engineTexts = lookupAppLocalizations(const Locale('id')));

  testWidgets('the page names the permission and explains it before the dialog', (t) async {
    await pump(t, _FakeEngine());
    expect(find.text('Sora butuh Mikrofon'), findsOneWidget);
    expect(find.text('Izinkan'), findsOneWidget);
    expect(find.text('Nanti dulu'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('refused for good: the page offers the phone settings instead of a dialog', (t) async {
    await pump(t, _FakeEngine(refused: true));
    await t.tap(find.text('Izinkan'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('Buka pengaturan HP'), findsOneWidget);
    expect(find.text('Izinkan'), findsNothing);
    expect(t.takeException(), isNull);
  });
}
