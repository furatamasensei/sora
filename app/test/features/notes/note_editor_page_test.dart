import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/core/load_status.dart';
import 'package:sora/features/notes/bloc/notes_cubit.dart';
import 'package:sora/features/notes/data/memo.dart';
import 'package:sora/features/notes/data/notes_repository.dart';
import 'package:sora/features/notes/view/note_editor_page.dart';
import 'package:sora/features/notes/view/widgets/note_toolbar.dart';

class MockNotes extends Mock implements NotesRepository {}

void main() {
  setUpAll(() {
    registerFallbackValue(const Memo());
    registerFallbackValue(<String, Memo?>{});
  });

  Future<MockNotes> edit(
    WidgetTester t, {
    required String id,
    String? folder,
    Memos memos = const {},
    bool settle = true,
    double textScale = 1,
  }) async {
    final repo = MockNotes();
    when(() => repo.uploaded).thenAnswer((_) => const Stream.empty());
    when(() => repo.saveAll(any())).thenAnswer((_) async => true);
    when(() => repo.save(any(), any())).thenAnswer((_) async => true);
    final cubit = NotesCubit(repo)..emit(NotesState(memos: memos, status: LoadStatus.ready, folder: folder));
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (c, _) => TextButton(onPressed: () => c.push('/e', extra: (cubit: cubit, id: id)), child: const Text('buka')),
        ),
        GoRoute(path: '/e', builder: (_, s) => NoteEditorPage(args: s.extra! as NoteEditorArgs)),
      ],
    );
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
    await t.tap(find.text('buka'));
    if (settle) await t.pumpAndSettle();
    return repo;
  }

  Future<void> leave(WidgetTester t) async {
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
  }

  testWidgets('a new note is made in the folder being viewed', (t) async {
    final repo = await edit(t, id: 'n1', folder: 'f1', memos: {'f1': const Memo(title: 'Kerja', folder: true)});
    await t.enterText(find.byType(TextField).first, 'Judul');
    await leave(t);
    final saved = verify(() => repo.save('n1', captureAny())).captured.single as Memo;
    expect(saved.inFolder, 'f1');
  });

  testWidgets('editing a note keeps its folder', (t) async {
    final repo = await edit(
      t,
      id: 'a',
      memos: {'f1': const Memo(title: 'Kerja', folder: true), 'a': const Memo(title: 'Lama', body: 'x', inFolder: 'f1')},
    );
    await t.enterText(find.byType(TextField).first, 'Baru');
    await leave(t);
    final saved = verify(() => repo.save('a', captureAny())).captured.single as Memo;
    expect((saved.title, saved.inFolder), ('Baru', 'f1'));
  });

  testWidgets('the note shows on the first frame, its toolbar on the next (a lighter first frame)', (t) async {
    await edit(t, id: 'a', memos: {'a': const Memo(title: 'Lama', body: 'isi')}, settle: false);
    // a pushed page's first frame is built offstage
    while (find.byType(QuillEditor, skipOffstage: false).evaluate().isEmpty) {
      await t.pump();
    }
    expect(find.byType(NoteToolbar, skipOffstage: false), findsNothing);
    await t.pump();
    expect(find.byType(NoteToolbar, skipOffstage: false), findsOneWidget);
  });

  testWidgets('a wide window keeps the writing to a readable column in the middle; a phone uses the whole width', (t) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await edit(t, id: 'a', memos: {'a': const Memo(title: 'Lama', body: 'isi')}, textScale: 1.6);
    expect(t.takeException(), isNull);
    expect(t.getTopLeft(find.byType(QuillEditor)).dx, lessThan(20), reason: 'a phone writes across the screen');

    t.view.physicalSize = const Size(1280, 800);
    await t.pumpAndSettle();
    final editor = t.getRect(find.byType(QuillEditor));
    expect(editor.width, lessThanOrEqualTo(640), reason: 'a readable line length, not a full-width desktop row');
    expect(editor.center.dx, closeTo(640, 1), reason: 'the column sits in the middle of the window');
    expect(t.takeException(), isNull);
  });
}
