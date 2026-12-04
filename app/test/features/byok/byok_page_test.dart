import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/byok/data/byok_repository.dart';
import 'package:sora/features/byok/view/byok_page.dart';

import '../../support/fake_server.dart';
import 'byok_store.dart';

/// The page under a repository holding the server's snapshot, as the app's sign-in prefetch leaves it.
Future<ByokRepository> pump(WidgetTester t, {ByokStore? store}) async {
  store ??= ByokStore();
  final repo = ByokRepository(apiOn(ScriptedServer(store.handle)));
  await t.runAsync(repo.prefetch); // real async work: the widget test's fake clock would never finish it
  await t.pumpWidget(
    RepositoryProvider.value(
      value: repo,
      child: MaterialApp(
        home: const ByokPage(),
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        builder: (c, child) => withFlutterMaterial(c, child!),
      ),
    ),
  );
  await t.pumpAndSettle();
  return repo;
}

void main() {
  testWidgets('byok: the saved key, a new key added and the old one deleted after asking', (t) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final store = ByokStore();
    await pump(t, store: store);

    expect(find.text('Kunci API sendiri'), findsOneWidget);
    expect(find.text('OpenAI'), findsOneWidget);
    expect(find.textContaining('9f3a'), findsOneWidget);
    expect(find.text('Bawaan Sora'), findsNWidgets(3), reason: 'chat, transcription and audio start on Sora');

    await t.tap(find.text('Tambah kunci'));
    await t.pumpAndSettle();
    await t.tap(find.text('Anthropic'));
    await t.enterText(find.byType(TextField), 'sk-ant-4242');
    await t.pump(); // the button reads the chosen provider and the typed key on the next frame
    await t.tap(find.widgetWithText(FilledButton, 'Simpan'));
    await t.pumpAndSettle();
    expect(store.keys.containsKey('anthropic'), isTrue);
    expect(find.textContaining('4242'), findsOneWidget);

    await t.tap(find.byTooltip('Hapus').first);
    await t.pumpAndSettle();
    expect(find.text('Hapus kunci ini?'), findsOneWidget);
    await t.tap(find.widgetWithText(FilledButton, 'Hapus'));
    await t.pumpAndSettle();
    expect(store.keys.containsKey('openai'), isFalse);
    expect(store.keys.containsKey('anthropic'), isTrue);
  });

  testWidgets('byok: a capability picks a provider, then one of its models', (t) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final store = ByokStore();
    await pump(t, store: store);

    await t.tap(find.text('Transkripsi suara'));
    await t.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(BottomSheet), matching: find.text('Bawaan Sora')),
      findsOneWidget,
    );
    await t.tap(find.descendant(of: find.byType(BottomSheet), matching: find.text('OpenAI')));
    await t.pumpAndSettle();
    expect(find.text('Pilih model'), findsOneWidget);
    await t.tap(find.text('gpt-4o-mini'));
    await t.pumpAndSettle();

    expect(store.routes['stt']!['provider'], 'openai');
    expect(store.routes['stt']!['model'], 'gpt-4o-mini');
    expect(find.textContaining('gpt-4o-mini'), findsOneWidget);
    expect(store.modelsCalls, ['/keys/openai/models']);
  });

  testWidgets('byok: a refused key is said in the sheet and nothing is saved', (t) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final store = ByokStore();
    await pump(t, store: store);

    await t.tap(find.text('Tambah kunci'));
    await t.pumpAndSettle();
    await t.tap(find.text('Anthropic'));
    await t.enterText(find.byType(TextField), 'bad');
    await t.pump(); // the button reads the chosen provider and the typed key on the next frame
    await t.tap(find.widgetWithText(FilledButton, 'Simpan'));
    await t.pumpAndSettle();
    expect(find.text('Penyedia menolak kunci ini.'), findsOneWidget);
    expect(store.keys.containsKey('anthropic'), isFalse);
  });
}
