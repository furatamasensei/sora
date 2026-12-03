import 'package:flutter_bloc/flutter_bloc.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as fm;
import 'package:flutter_quill/flutter_quill.dart' show Attribute, BlockEmbed, ChangeSource, Embed, QuillEditor, QuillRawEditor, QuillRawEditorState;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/features/notes/view/widgets/note_image.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/app/theme.dart';
import 'package:sora/core/network/api_client.dart';
import 'package:sora/features/agenda/data/agenda_repository.dart';
import 'package:sora/features/agenda/view/agenda_page.dart';
import 'package:sora/features/auth/data/google_auth.dart';
import 'package:sora/features/calendar/data/calendar_repository.dart';
import 'package:sora/features/notes/data/notes_repository.dart';
import 'package:sora/features/notes/view/note_editor_page.dart';
import 'package:sora/features/notes/view/notes_page.dart';
import 'package:sora/features/todo/data/todo_repository.dart';
import 'package:sora/features/todo/view/todo_list_page.dart';
import 'package:sora/features/todo/view/todo_lists_page.dart';
import 'package:sora/features/todo/view/todo_task_page.dart';
import 'package:sora/features/todo/view/widgets/creator_chip.dart';

import '../support/fake_server.dart';
import 'auth/auth_repository_test.dart' show NoGoogle;

/// The Sorarin server's `/notes` and `/memos`, merged per key like the real one.
class Store {
  final notes = <String, Object?>{
    'belanja': ['susu', {'text': 'telur', 'done': true}],
  };
  final settings = <String, Object?>{};
  final agenda = <String, Object?>{};
  final memos = <String, Object?>{
    'a': {'title': 'Rapat', 'body': 'budget Q1', 'updated': 1},
  };

  final deleted = <String>[];

  (int, Object?) handle(String m, String p, Object? b) {
    if (m == 'DELETE') deleted.add(p);
    if (p == '/calendar/status') return (200, {'connected': false});
    final store = switch (p) { '/notes' => notes, '/settings' => settings, '/agenda' => agenda, _ => memos };
    if (m == 'PUT') {
      for (final e in (b as Map).entries) {
        e.value == null ? store.remove(e.key) : store[e.key as String] = e.value;
      }
    }
    return (200, store);
  }
}

Future<Store> pump(WidgetTester t, String start, {Store? store}) async {
  store ??= Store();
  final ApiClient api = apiOn(ScriptedServer(store.handle));
  final GoogleAuth google = NoGoogle();
  final router = GoRouter(
    initialLocation: start,
    routes: [
      GoRoute(path: '/todo', builder: (_, _) => const TodoListsPage()),
      GoRoute(path: '/agenda', builder: (_, _) => const AgendaPage()),
      GoRoute(path: '/todo/list', builder: (_, s) => TodoListPage(args: s.extra! as TodoListPageArgs)),
      GoRoute(path: '/todo/task', builder: (_, s) => TodoTaskPage(args: s.extra! as TodoTaskArgs)),
      GoRoute(path: '/notes', builder: (_, _) => const NotesPage()),
      GoRoute(path: '/notes/edit', builder: (_, s) => NoteEditorPage(args: s.extra! as NoteEditorArgs)),
    ],
  );
  await t.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider(create: (_) => TodoRepository(api)),
        RepositoryProvider(create: (_) => AgendaRepository(api)),
        RepositoryProvider(create: (_) => NotesRepository(api)),
        RepositoryProvider(create: (_) => CalendarRepository(api: api, google: google)),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        theme: lightTheme,
        builder: (c, child) => withFlutterMaterial(c, child!),
      ),
    ),
  );
  await t.pumpAndSettle();
  return store;
}

/// The app pins Locale('id'), so Material's back tooltip is Indonesian and `pageBack` (tooltip 'Back') finds nothing.
Future<void> back(WidgetTester t) async {
  await t.tap(find.byTooltip('Kembali'));
  await t.pump();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('to-do: expand a list, add, check off', (t) async {
    final store = await pump(t, '/todo');
    expect(find.widgetWithText(AppBar, 'To-do'), findsOneWidget);
    final progress = t.widget<CircularProgressIndicator>(find.byType(CircularProgressIndicator));
    expect((progress.value, progress.semanticsLabel), (0.5, '1 dari 2 selesai'));
    // the ring opens the list in place, like a task's ring opens its subtasks
    await t.tap(find.byType(CircularProgressIndicator));
    await t.pumpAndSettle();
    await t.enterText(find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Tambah…'), 'roti');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(store.notes['belanja'], ['susu', {'text': 'telur', 'done': true}, 'roti']);
    await t.tap(find.byType(Checkbox).at(1)); // 0 is the list's own (marks all, after asking)
    await t.pumpAndSettle();
    expect((store.notes['belanja'] as List).first, {'text': 'susu', 'done': true});
    // long press edits in place, Enter applies
    await t.longPress(find.text('telur'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'telur'), 'telur ayam');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect((store.notes['belanja'] as List)[1], {'text': 'telur ayam', 'done': true});
    expect(find.text('telur ayam'), findsOneWidget);
  });

  testWidgets('notes: write a new one, it shows in the list and on the server', (t) async {
    final store = await pump(t, '/notes');
    expect(find.text('Rapat'), findsOneWidget);
    // the add button opens to a new note or a new folder
    await t.tap(find.byTooltip('Tambah'));
    await t.pumpAndSettle();
    await t.tap(find.text('Catatan baru'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).at(0), 'Belanja bulanan');
    // the body is a formatted editor, saved as markdown
    t.widget<QuillEditor>(find.byType(QuillEditor)).controller
      ..replaceText(0, 0, 'beras 5kg', null)
      ..formatText(0, 5, Attribute.bold);
    // its text-selection menu (copy, paste…) needs package:flutter's Material texts, above the page
    await t.tap(find.byType(QuillEditor));
    await t.pump();
    t.widget<QuillEditor>(find.byType(QuillEditor)).controller.updateSelection(const TextSelection(baseOffset: 0, extentOffset: 5), ChangeSource.local);
    await t.pump();
    // heading picker first in the scrolling formats; undo and redo fixed on the right, outside them
    expect(t.getTopLeft(find.text('Normal')).dx, lessThan(t.getTopLeft(find.byTooltip('Tebal')).dx));
    final screen = t.view.physicalSize.width / t.view.devicePixelRatio;
    expect(t.getTopRight(find.byTooltip('Redo')).dx, greaterThan(screen - 60));
    expect(t.getTopRight(find.byTooltip('Undo')).dx, lessThanOrEqualTo(t.getTopLeft(find.byTooltip('Redo')).dx));
    expect(t.getTopRight(find.byType(SingleChildScrollView).last).dx, lessThanOrEqualTo(t.getTopLeft(find.byTooltip('Undo')).dx));
    // an active format is a coloured icon, not a filled button
    final bold = t.widget<fm.IconButton>(find.descendant(of: find.byTooltip('Tebal'), matching: find.byType(fm.IconButton)));
    expect(bold.style?.backgroundColor?.resolve({}), Colors.transparent);
    expect(bold.style?.foregroundColor?.resolve({}), isNot(Colors.transparent));
    t.state<QuillRawEditorState>(find.byType(QuillRawEditor)).showToolbar();
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('Salin'), findsOneWidget);
    expect(find.text('Copy'), findsNothing);
    await back(t);
    await t.pumpAndSettle();
    expect(find.text('Belanja bulanan'), findsOneWidget);
    expect(store.memos.values.whereType<Map>().any((m) => m['title'] == 'Belanja bulanan' && m['body'] == '**beras** 5kg'), isTrue);
  });

  testWidgets('notes: an image in a note is saved as an attachment line and shows on its card', (t) async {
    final store = await pump(t, '/notes');
    // the add button opens to a new note or a new folder
    await t.tap(find.byTooltip('Tambah'));
    await t.pumpAndSettle();
    await t.tap(find.text('Catatan baru'));
    await t.pumpAndSettle();
    expect(find.byTooltip('Gambar'), findsOneWidget);
    await t.enterText(find.byType(TextField).at(0), 'Foto');
    t.widget<QuillEditor>(find.byType(QuillEditor)).controller
      ..replaceText(0, 0, 'teks', null)
      ..replaceText(4, 0, BlockEmbed.image('att:img1'), null);
    await t.pump();
    expect(find.byType(NoteImage), findsOneWidget);
    await back(t);
    await t.pumpAndSettle();
    final body = store.memos.values.whereType<Map>().firstWhere((m) => m['title'] == 'Foto')['body'];
    expect(body, 'teks\n![](att:img1)');
    expect(find.byType(NoteImage), findsOneWidget, reason: 'the card shows the first image');
  });

  testWidgets('notes: an image taken out in the editor is deleted from the server', (t) async {
    final store = Store()..memos['p'] = {'title': 'Foto', 'body': 'teks\n![](att:old1)', 'updated': 2};
    await pump(t, '/notes', store: store);
    await t.tap(find.text('Foto'));
    await t.pumpAndSettle();
    final c = t.widget<QuillEditor>(find.byType(QuillEditor)).controller;
    final at = c.document.toPlainText().indexOf(Embed.kObjectReplacementCharacter);
    c.replaceText(at, 1, '', null);
    await t.pump();
    await back(t);
    await t.pumpAndSettle();
    expect((store.memos['p']! as Map)['body'], isNot(contains('old1')));
    expect(store.deleted, ['/attachments/old1']);
  });

  testWidgets('to-do: a tap on a list opens its page, with the same tasks and add row', (t) async {
    final store = await pump(t, '/todo');
    await t.tap(find.text('belanja'));
    await t.pumpAndSettle();
    expect(find.byType(TodoListPage), findsOneWidget);
    expect(find.text('susu'), findsOneWidget);
    expect(find.byTooltip('Hapus daftar'), findsOneWidget);
    await t.enterText(find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Tambah…'), 'roti');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(store.notes['belanja'], ['susu', {'text': 'telur', 'done': true}, 'roti']);
    await t.tap(find.text('susu'));
    await t.pumpAndSettle();
    expect(find.byType(TodoTaskPage), findsOneWidget, reason: 'its tasks open their own page');
  });

  testWidgets('to-do: deleting a list from its page empties it and goes back', (t) async {
    final store = await pump(t, '/todo');
    await t.tap(find.text('belanja'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Hapus daftar'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Hapus'));
    await t.pumpAndSettle();
    expect(store.notes['belanja'], isEmpty);
    expect(find.byType(TodoListPage), findsNothing);
  });

  testWidgets('to-do: a list page has the same description and attachments sections as a task page', (t) async {
    t.view.physicalSize = const Size(800, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = await pump(t, '/todo');
    await t.tap(find.text('belanja'));
    await t.pumpAndSettle();
    expect(find.text('Deskripsi Task'), findsOneWidget);
    expect(find.text('Lampiran'), findsOneWidget);
    expect(find.text('Tambah'), findsOneWidget);
    await t.enterText(find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Tambahkan deskripsi…'), 'tiap awal bulan');
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    expect((store.settings['todo_meta'] as Map)['belanja'], {'desc': 'tiap awal bulan'});
  });

  testWidgets('to-do: the app bar filter narrows the lists; reset shows them again', (t) async {
    await pump(t, '/todo');
    expect(find.byTooltip('Filter'), findsOneWidget);
    expect(t.widget<Icon>(find.descendant(of: find.byTooltip('Filter'), matching: find.byType(Icon))).size, 20);
    await t.tap(find.byTooltip('Filter'));
    await t.pumpAndSettle();
    // Material's chip at its default size, in the to-do look: a pill without a border, the to-do fills
    // the look comes from the app theme's chipTheme (one chip look app-wide), not per-chip overrides
    final chips = Theme.of(t.element(find.widgetWithText(FilterChip, 'Terlambat'))).chipTheme;
    expect(chips.shape, isA<StadiumBorder>());
    expect(chips.side, BorderSide.none);
    expect(chips.showCheckmark, isFalse);
    for (final who in ['Saya', 'Sora']) {
      expect(find.descendant(of: find.widgetWithText(FilterChip, who), matching: find.byType(CreatorAvatar)), findsOneWidget, reason: who);
    }
    expect(t.getSize(find.widgetWithText(FilterChip, 'Terlambat')).height, greaterThanOrEqualTo(32), reason: 'Material size');
    await t.tap(find.text('Terlambat'));
    await t.pumpAndSettle();
    expect(t.widget<FilterChip>(find.widgetWithText(FilterChip, 'Terlambat')).selected, isTrue);
    await t.tapAt(const Offset(10, 10)); // close the sheet
    await t.pumpAndSettle();
    expect(find.text('belanja'), findsNothing, reason: 'nothing in it is late');
    expect(find.text('Tidak ada yang cocok dengan filter'), findsOneWidget);
    expect(find.byTooltip('Filter (aktif)'), findsOneWidget);
    expect(find.descendant(of: find.byTooltip('Filter (aktif)'), matching: find.text('1')), findsOneWidget, reason: 'a badge counts the filters on');
    await t.tap(find.byTooltip('Filter (aktif)'));
    await t.pumpAndSettle();
    await t.tap(find.text('Reset'));
    await t.pumpAndSettle();
    expect(find.text('belanja'), findsOneWidget);
    expect(find.byTooltip('Filter'), findsOneWidget);
  });

  testWidgets('agenda: renders calendar page and shows daily entries', (t) async {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final today = '${now.year}-${two(now.month)}-${two(now.day)}';
    final store = Store()
      ..agenda['a1'] = {'title': 'Standup pagi', 'start': '${today}T09:00', 'end': '${today}T09:30'};
    await pump(t, '/agenda', store: store);
    expect(find.widgetWithText(AppBar, 'Agenda'), findsOneWidget);
    expect(find.text('Standup pagi'), findsOneWidget);
    expect(find.byTooltip('Tambah agenda'), findsOneWidget);
  });
}
