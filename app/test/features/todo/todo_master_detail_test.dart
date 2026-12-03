import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/calendar/data/calendar_repository.dart';
import 'package:sora/features/todo/bloc/todo_list_cubit.dart';
import 'package:sora/features/todo/bloc/todo_lists_cubit.dart';
import 'package:sora/features/todo/data/todo_item.dart';
import 'package:sora/features/todo/data/todo_repository.dart';
import 'package:sora/features/todo/view/todo_list_page.dart';
import 'package:sora/features/todo/view/todo_task_page.dart';
import 'package:sora/features/todo/view/widgets/todo_list_card.dart';

import '../../support/fake_server.dart';
import '../auth/auth_repository_test.dart' show NoGoogle;
import 'todo_cubit_test.dart' show MockCalendar, fakeRepo;

Future<void> _open(WidgetTester t, {required Size size, double textScale = 1}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final items = {
    'belanja': [const TodoItem('susu', desc: 'pakai aplikasi'), const TodoItem('telur')],
  };
  final repo = fakeRepo(items);
  final cubit = TodoListCubit(repo: repo, calendar: MockCalendar(), name: 'belanja');
  await cubit.load();
  final lists = TodoListsCubit(repo);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => TodoListPage(args: (cubit: cubit, lists: lists, name: 'belanja', tags: const {}, showDone: false, onChanged: (_) {}, task: null)),
      ),
      GoRoute(path: '/todo/task', builder: (_, s) => TodoTaskPage(args: s.extra! as TodoTaskArgs)),
    ],
  );
  addTearDown(router.dispose);
  final api = apiOn(ScriptedServer((m, p, b) => (200, <String, Object?>{})));
  await t.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider<TodoRepository>.value(value: repo),
        RepositoryProvider(create: (_) => CalendarRepository(api: api, google: NoGoogle())),
        BlocProvider.value(value: lists),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: flutterMaterialDelegates,
        supportedLocales: appLocales,
        locale: const Locale('id'),
        builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  testWidgets('a wide window shows the picked task beside its list, without a new route', (t) async {
    await _open(t, size: const Size(1280, 800));
    expect(find.text('Pilih tugas untuk melihatnya di sini'), findsOneWidget);
    expect(find.byType(TodoTaskPage), findsNothing);

    await t.tap(find.text('susu'));
    await t.pumpAndSettle();

    expect(find.byType(TodoListPage), findsOneWidget, reason: 'still the same route');
    expect(find.byType(TodoTaskPage), findsOneWidget);
    expect(find.text('Pilih tugas untuk melihatnya di sini'), findsNothing);
    final list = t.getRect(find.byType(TodoListCard));
    final detail = t.getRect(find.byType(TodoTaskPage));
    expect(detail.left, greaterThanOrEqualTo(list.right), reason: 'beside, not over');
    expect(list.width, lessThan(detail.width), reason: 'the list is the narrower, about 40%');

    await t.tap(find.text('telur'));
    await t.pumpAndSettle();
    expect(find.byType(TodoTaskPage), findsOneWidget, reason: 'the detail follows the selection');
    expect(find.text('pakai aplikasi'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('a phone still pushes the task as a page', (t) async {
    await _open(t, size: const Size(360, 740));
    expect(find.text('Pilih tugas untuk melihatnya di sini'), findsNothing);

    await t.tap(find.text('susu'));
    await t.pumpAndSettle();

    expect(find.byType(TodoTaskPage), findsOneWidget);
    expect(find.byType(TodoListCard), findsNothing, reason: 'a page of its own covers the list');
    expect(t.takeException(), isNull);
  });

  testWidgets('a phone fits large text', (t) async {
    await _open(t, size: const Size(360, 740), textScale: 1.6);
    await t.tap(find.text('susu'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}
