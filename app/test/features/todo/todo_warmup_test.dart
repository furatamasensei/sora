import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/calendar/data/calendar_repository.dart';
import 'package:sora/features/todo/data/todo_repository.dart';
import 'package:sora/features/todo/view/todo_lists_page.dart';
import 'package:sora/features/todo/view/todo_task_page.dart';
import 'package:sora/features/todo/view/widgets/detail_sections.dart';
import 'package:sora/features/todo/view/widgets/todo_list_card.dart';

import '../../support/fake_server.dart';
import '../auth/auth_repository_test.dart' show NoGoogle;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('after the prefetch the to-do view is built once offstage (no network), then dropped', (t) async {
    final calls = <String>[];
    final api = apiOn(ScriptedServer((m, p, b) {
      calls.add('$m $p');
      return switch (p) {
        '/notes' => (200, {'belanja': ['susu']}),
        _ => (200, <String, Object?>{}),
      };
    }));
    final repo = TodoRepository(api);
    await t.pumpWidget(
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider.value(value: repo),
          RepositoryProvider(create: (_) => CalendarRepository(api: api, google: NoGoogle())),
        ],
        child: MaterialApp(
          localizationsDelegates: flutterMaterialDelegates,
          supportedLocales: appLocales,
          locale: const Locale('id'),
          home: const Scaffold(body: Stack(children: [TodoWarmup()])),
        ),
      ),
    );
    expect(find.byType(TodoListCard, skipOffstage: false), findsNothing, reason: 'nothing before the prefetch');
    await t.runAsync(repo.prefetch);
    final before = calls.length;
    await t.pump();
    expect(find.byType(TodoListCard, skipOffstage: false), findsNWidgets(2), reason: 'the overview card and a list page, offstage');
    expect(find.byType(TodoTaskPage, skipOffstage: false), findsOneWidget, reason: 'a task page too');
    expect(find.byType(DetailSections, skipOffstage: false), findsNWidgets(2));
    expect(find.byType(TodoListCard), findsNothing, reason: 'never shown');
    await t.pump();
    await t.pump();
    expect(find.byType(TodoListCard, skipOffstage: false), findsNothing, reason: 'then dropped');
    expect(find.byType(TodoTaskPage, skipOffstage: false), findsNothing);
    expect(calls.length, before, reason: 'the warm-up loads nothing');
  });
}
