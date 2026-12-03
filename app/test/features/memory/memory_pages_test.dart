import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/memory/data/memory_repository.dart';
import 'package:sora/features/memory/view/instructions_page.dart';
import 'package:sora/features/memory/view/memory_page.dart';

import '../../support/memory_server.dart';

/// The page under a repository holding the store's data, as the app's sign-in prefetch leaves it.
Future<MemoryRepository> pump(WidgetTester t, Widget page, {MemoryStore? store}) async {
  store ??= MemoryStore();
  final repo = MemoryRepository(memoryApi(store));
  // dio waits on a timer: outside a pump the widget test's fake clock never fires it
  await t.runAsync(repo.prefetch);
  await t.pumpWidget(
    RepositoryProvider.value(
      value: repo,
      child: MaterialApp(
        home: page,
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
  testWidgets('memory: every fact, newest first, deleted one by one', (t) async {
    await pump(t, const MemoryPage());
    expect(find.text('namanya Donny'), findsOneWidget);
    expect(find.text('suka kopi tanpa gula'), findsOneWidget);

    await t.tap(find.byTooltip('Lupakan').first);
    await t.pumpAndSettle();
    expect(find.text('namanya Donny'), findsNothing);
    expect(find.text('suka kopi tanpa gula'), findsOneWidget);
  });

  testWidgets('memory: forget all asks first, then leaves the empty state', (t) async {
    await pump(t, const MemoryPage());
    await t.tap(find.byTooltip('Hapus semua'));
    await t.pumpAndSettle();
    expect(find.text('Hapus semua ingatan?'), findsOneWidget);
    await t.tap(find.widgetWithText(FilledButton, 'Hapus semua'));
    await t.pumpAndSettle();
    expect(find.text('namanya Donny'), findsNothing);
    expect(find.textContaining('Belum ada yang diingat'), findsOneWidget);
  });

  testWidgets('instructions: the account\'s text, a live counter and a save after typing', (t) async {
    final store = MemoryStore()..settings['about'] = 'Aku Donny.';
    await pump(t, const InstructionsPage(), store: store);

    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(2));
    expect(find.text('Aku Donny.'), findsOneWidget);
    expect(find.text('0/1500'), findsOneWidget, reason: 'the empty style field shows its counter');

    await t.enterText(fields.first, 'Aku Donny, tinggal di Nganjuk.');
    await t.pump(const Duration(milliseconds: 700));
    await t.pumpAndSettle();
    expect(store.settings['about'], 'Aku Donny, tinggal di Nganjuk.');
    expect(find.text('Tersimpan'), findsOneWidget);
  });
}
