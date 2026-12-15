import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/calendar/data/calendar_repository.dart';
import 'package:sora/features/todo/bloc/todo_list_cubit.dart';
import 'package:sora/features/todo/bloc/todo_lists_cubit.dart';
import 'package:sora/features/todo/data/todo_item.dart';
import 'package:sora/features/todo/data/todo_repository.dart';
import 'package:sora/features/todo/view/todo_list_page.dart';
import 'package:sora/features/todo/view/todo_lists_page.dart';
import 'package:sora/features/todo/view/todo_task_page.dart';
import 'package:sora/features/todo/view/widgets/todo_list_card.dart';

import '../../support/fake_server.dart';
import '../auth/auth_repository_test.dart' show NoGoogle;
import 'todo_cubit_test.dart' show MockCalendar, fakeRepo;

/// An app in Indonesian with delegates and the given window, as the app's own does.
Future<void> _pumpApp(WidgetTester t, Widget home, {Size size = const Size(360, 740), double textScale = 1}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final api = apiOn(ScriptedServer((m, p, b) => (200, <String, Object?>{})));
  final repo = fakeRepo({
    'belanja': [const TodoItem('susu')],
    'kerja': [const TodoItem('laporan')],
  });
  await t.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider<TodoRepository>.value(value: repo),
        RepositoryProvider(create: (_) => CalendarRepository(api: api, google: NoGoogle())),
      ],
      child: MaterialApp(
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: home,
      ),
    ),
  );
  // Ahem makes every name wider than its row, so the marquees (MarqueeText, ChipRow) run for ever: pumpAndSettle would
  // never settle. A fixed pump lays everything out; the tear-down unmounts the tree and lets their last timers fire.
  await t.pump();
  await t.pump(const Duration(milliseconds: 600));
  addTearDown(() async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });
}

void main() {
  testWidgets('a wide window lays the lists out in columns', (t) async {
    await _pumpApp(t, const TodoListsPage(), size: const Size(1280, 800));

    final cards = find.byType(TodoListCard);
    expect(cards, findsNWidgets(2));
    final first = t.getRect(cards.at(0));
    final second = t.getRect(cards.at(1));
    expect(second.top, first.top, reason: 'two columns: the same row');
    expect(second.left, greaterThan(first.right), reason: 'side by side');
    expect(t.takeException(), isNull);
  });

  testWidgets('a phone keeps one column', (t) async {
    await _pumpApp(t, const TodoListsPage());

    final cards = find.byType(TodoListCard);
    expect(cards, findsNWidgets(2));
    expect(t.getRect(cards.at(1)).top, greaterThan(t.getRect(cards.at(0)).top));
    expect(t.takeException(), isNull);
  });

  testWidgets('the overview fits large text on a phone', (t) async {
    await _pumpApp(t, const TodoListsPage(), textScale: 1.6);
    expect(t.takeException(), isNull);
  });

  testWidgets('a list page fits a phone and a wide window', (t) async {
    final cubit = TodoListCubit(
      repo: fakeRepo({
        'belanja': [
          const TodoItem('susu'),
          TodoItem('telur', due: DateTime(2026, 12, 2, 9)),
        ],
      }),
      calendar: MockCalendar(),
      name: 'belanja',
    );
    await cubit.load();
    final lists = TodoListsCubit(fakeRepo({'belanja': [const TodoItem('susu')]}));
    final page = TodoListPage(args: (cubit: cubit, lists: lists, name: 'belanja', tags: const {}, showDone: false, onChanged: (_) {}, task: null));

    await _pumpApp(t, page);
    expect(t.takeException(), isNull);

    await _pumpApp(t, page, size: const Size(1280, 800));
    expect(t.takeException(), isNull);
  });

  testWidgets('a task page fits a phone, large text and a wide window', (t) async {
    final cubit = TodoListCubit(
      repo: fakeRepo({
        'belanja': [
          const TodoItem('susu', desc: 'pakai aplikasi', children: [TodoItem('susu rendah lemak')]),
        ],
      }),
      calendar: MockCalendar(),
      name: 'belanja',
    );
    await cubit.load();
    Future<void> none(List<String> _, TodoItem _) async {}
    final actions = TodoTaskActions(
      toggle: none,
      pickDue: none,
      pickDate: none,
      pickTime: none,
      tags: none,
      remove: none,
      clearDue: (_) async {},
      attach: (_) async {},
      openAttachment: (_) async {},
      removeAttachment: (_, _) async {},
      preview: (_) async => null,
    );
    final page = TodoTaskPage(
      args: (cubit: cubit, path: ['susu'], tags: const {}, actions: actions, onOpenList: () {}),
    );

    await _pumpApp(t, page);
    expect(t.takeException(), isNull);

    await _pumpApp(t, page, textScale: 1.6);
    expect(t.takeException(), isNull);

    await _pumpApp(t, page, size: const Size(1280, 800));
    expect(t.takeException(), isNull);
  });
}
