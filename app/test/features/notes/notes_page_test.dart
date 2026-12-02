import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/notes/bloc/notes_cubit.dart';
import 'package:sora/features/notes/data/memo.dart';
import 'package:sora/features/notes/data/notes_repository.dart';
import 'package:sora/features/notes/view/notes_page.dart';

class MockNotes extends Mock implements NotesRepository {}

void main() {
  setUpAll(() {
    registerFallbackValue(const Memo());
    registerFallbackValue(<String, Memo?>{});
  });

  const memos = <String, Memo>{
    'k': Memo(title: 'Kerja', folder: true, updated: 9),
    'a': Memo(title: 'Rapat', body: 'budget', updated: 2),
    'b': Memo(title: 'Belanja', body: 'susu', updated: 1),
    'c': Memo(title: 'Laporan', body: 'x', inFolder: 'k', updated: 1),
  };

  Future<MockNotes> show(WidgetTester t, {bool settle = true, Size size = const Size(800, 1600), double textScale = 1}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final repo = MockNotes();
    when(() => repo.snapshot).thenReturn(memos);
    when(repo.cached).thenAnswer((_) async => null);
    when(repo.fetch).thenAnswer((_) async => (memos: memos, stale: false));
    when(() => repo.saveAll(any())).thenAnswer((_) async => true);
    when(() => repo.save(any(), any())).thenAnswer((_) async => true);
    final router = GoRouter(routes: [GoRoute(path: '/', builder: (_, _) => const NotesPage())]);
    await t.pumpWidget(
      RepositoryProvider<NotesRepository>.value(
        value: repo,
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: flutterMaterialDelegates,
          supportedLocales: appLocales,
          locale: const Locale('id'),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
      ),
    );
    if (settle) await t.pumpAndSettle();
    return repo;
  }

  /// Holds on `from`, then (when `to` is given) drags onto it and lets go.
  Future<void> hold(WidgetTester t, Finder from, {Finder? to}) async {
    final g = await t.startGesture(t.getCenter(from));
    await t.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    await t.pump();
    if (to != null) {
      await g.moveBy(const Offset(0, 30));
      await t.pump();
      await g.moveTo(t.getCenter(to));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
    }
    await g.up();
    await t.pumpAndSettle();
  }

  testWidgets('the grid adds columns on a wide window and nothing overflows on a phone', (t) async {
    await show(t, size: const Size(360, 740), textScale: 1.6);
    expect(t.takeException(), isNull);
    final phoneNextRow = t.getTopLeft(find.text('Belanja')).dy;
    expect(phoneNextRow, greaterThan(t.getTopLeft(find.text('Rapat')).dy), reason: 'two columns wrap to a second row');

    await show(t, size: const Size(1280, 800));
    expect(t.takeException(), isNull);
    expect(
      t.getTopLeft(find.text('Belanja')).dy,
      t.getTopLeft(find.text('Rapat')).dy,
      reason: 'four columns keep the notes on one row',
    );
  });

  testWidgets('a folder shows as a card with its count; tapping it opens it with a path back', (t) async {
    await show(t);
    expect(find.text('Laporan'), findsNothing);
    expect(find.text('1 catatan'), findsOneWidget);
    await t.tap(find.text('Kerja'));
    await t.pumpAndSettle();
    expect(find.text('Laporan'), findsOneWidget);
    expect(find.text('Rapat'), findsNothing);
    await t.tap(find.text('Catatan').last);
    await t.pumpAndSettle();
    expect(find.text('Rapat'), findsOneWidget);
  });

  testWidgets('holding a note opens its menu', (t) async {
    await show(t);
    await hold(t, find.text('Rapat'));
    expect(find.text('Pindahkan ke…'), findsOneWidget);
    expect(find.text('Sematkan'), findsOneWidget);
  });

  testWidgets('dragging a note onto a folder moves it inside', (t) async {
    final repo = await show(t);
    await hold(t, find.text('Rapat'), to: find.text('Kerja'));
    final saved = verify(() => repo.saveAll(captureAny())).captured.single as Map<String, Memo?>;
    expect(saved['a']!.inFolder, 'k');
    expect(find.text('Rapat'), findsNothing);
    expect(find.text('Pindahkan ke…'), findsNothing, reason: 'moving closed the menu');
  });

  testWidgets('dragging a note onto a note makes a folder of both and asks its name', (t) async {
    final repo = await show(t);
    await hold(t, find.text('Belanja'), to: find.text('Rapat'));
    final saved = verify(() => repo.saveAll(captureAny())).captured.first as Map<String, Memo?>;
    final folder = saved.entries.firstWhere((e) => e.value!.folder);
    expect(folder.value!.title, 'Folder baru');
    expect((saved['a']!.inFolder, saved['b']!.inFolder), (folder.key, folder.key));
    await t.enterText(find.byType(TextField), 'Harian');
    await t.tap(find.text('Simpan'));
    await t.pumpAndSettle();
    expect(find.text('Harian'), findsOneWidget);
  });

  NotesCubit cubitOf(WidgetTester t) => BlocProvider.of<NotesCubit>(t.element(find.byType(Scaffold).first));

  double opacityOf(WidgetTester t, String text) =>
      t.widgetList<Opacity>(find.ancestor(of: find.text(text), matching: find.byType(Opacity))).fold(1.0, (a, o) => a * o.opacity);

  testWidgets('a card that moves to the other column after a re-flow stays visible', (t) async {
    await show(t);
    expect(opacityOf(t, 'Belanja'), 1);
    await cubitOf(t).delete('a');
    await t.pumpAndSettle();
    expect(opacityOf(t, 'Belanja'), 1);
  });

  testWidgets('opening a folder and going straight back does not break', (t) async {
    await show(t);
    final c = cubitOf(t);
    c.open('k');
    await t.pump(const Duration(milliseconds: 50));
    c.open(null);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('Rapat'), findsOneWidget);
  });

  testWidgets('the path back sits at the left edge', (t) async {
    await show(t);
    await t.tap(find.text('Kerja'));
    await t.pumpAndSettle();
    final top = find.widgetWithText(TextButton, 'Catatan');
    final card = find.ancestor(of: find.text('Laporan'), matching: find.byType(Card));
    expect(t.getTopLeft(top).dx, t.getTopLeft(card).dx, reason: 'lined up with the grid\'s left edge');
  });

  testWidgets('the add button opens to a new note or a new folder', (t) async {
    final repo = await show(t);
    expect(find.byTooltip('Folder baru'), findsNothing, reason: 'no longer in the app bar');
    await t.tap(find.byTooltip('Tambah'));
    await t.pumpAndSettle();
    expect(find.text('Catatan baru'), findsOneWidget);
    await t.tap(find.text('Folder baru'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Ide');
    await t.tap(find.text('Buat'));
    await t.pumpAndSettle();
    final saved = verify(() => repo.saveAll(captureAny())).captured.single as Map<String, Memo?>;
    expect(saved.values.single!.title, 'Ide');
    expect(find.text('Ide'), findsOneWidget);
  });

  testWidgets('search finds notes in every folder', (t) async {
    await show(t);
    await t.tap(find.byTooltip('Cari'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'lapor');
    await t.pumpAndSettle();
    expect(find.text('Laporan'), findsOneWidget);
    expect(find.text('Rapat'), findsNothing);
    expect(find.text('Kerja'), findsNothing, reason: 'folders are not results');
    await t.tap(find.byTooltip('Tutup pencarian'));
    await t.pumpAndSettle();
    expect(find.text('Rapat'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('cards known when the page opens show fully on its first frame', (t) async {
    await show(t, settle: false);
    expect(opacityOf(t, 'Rapat'), 1);
    expect(opacityOf(t, 'Kerja'), 1);
  });

  testWidgets('a folder can be starred from its menu', (t) async {
    await show(t);
    expect(find.byIcon(TablerIcons.starFilled), findsNothing);
    await hold(t, find.text('Kerja'));
    await t.tap(find.text('Bintangi'));
    await t.pumpAndSettle();
    expect(find.byIcon(TablerIcons.starFilled), findsOneWidget);
    await hold(t, find.text('Kerja'));
    expect(find.text('Lepas bintang'), findsOneWidget);
  });

  testWidgets('a folder colour is picked from the palette', (t) async {
    final repo = await show(t);
    await hold(t, find.text('Kerja'));
    await t.tap(find.text('Warna…'));
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel('Warna 1'));
    await t.pumpAndSettle();
    final saved = verify(() => repo.saveAll(captureAny())).captured.single as Map<String, Memo?>;
    expect(saved['k']!.color, '#E57373');
    final icon = t.widget<Icon>(find.descendant(of: find.ancestor(of: find.text('Kerja'), matching: find.byType(Card)), matching: find.byType(Icon)).first);
    expect(icon.color, const Color(0xFFE57373));
  });

  testWidgets('the menu shows Hapus in red', (t) async {
    await show(t);
    await hold(t, find.text('Rapat'));
    final error = Theme.of(t.element(find.text('Hapus'))).colorScheme.error;
    expect(t.widget<Text>(find.text('Hapus')).style?.color, error);
    final icon = t.widget<Icon>(find.descendant(of: find.ancestor(of: find.text('Hapus'), matching: find.byType(Row)).first, matching: find.byType(Icon)));
    expect(icon.color, error);
    expect(t.widget<Text>(find.text('Pindahkan ke…')).style?.color, isNot(error));
  });
}
