import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/agenda/data/agenda_event.dart';
import 'package:sora/features/agenda/data/agenda_repository.dart';
import 'package:sora/features/finance/data/debt.dart';
import 'package:sora/features/finance/data/finance_repository.dart';
import 'package:sora/features/finance/data/txn.dart';
import 'package:sora/features/reminders/data/reminder_store.dart';
import 'package:sora/features/reminders/view/notifications_page.dart';
import 'package:sora/features/todo/data/todo_item.dart';
import 'package:sora/features/todo/data/todo_repository.dart';

class _Agenda extends Mock implements AgendaRepository {}

class _Todo extends Mock implements TodoRepository {}

class _Finance extends Mock implements FinanceRepository {}

void main() {
  final now = DateTime(2026, 12, 4, 9);
  final lateEvent = AgendaEvent(
    id: 'e1',
    title: 'Rapat malam',
    start: DateTime(2026, 12, 3, 20),
    end: DateTime(2026, 12, 4, 16),
    location: 'Kantor',
  );

  Future<void> show(
    WidgetTester t, {
    AgendaEvents events = const {},
    TodoLists? lists,
    Map<String, Debt> debts = const {},
  }) async {
    t.view.physicalSize = const Size(800, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    final agenda = _Agenda();
    when(() => agenda.snapshot).thenReturn(events);
    final todo = _Todo();
    when(() => todo.snapshot).thenReturn((
      lists: lists ?? <String, List<TodoItem>>{},
      order: const <String>[],
      tags: const <String, String>{},
      meta: const <String, TodoMeta>{},
    ));
    final finance = _Finance();
    when(() => finance.snapshot).thenReturn(FinData(debts: debts));
    await t.pumpWidget(
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider<AgendaRepository>.value(value: agenda),
          RepositoryProvider<TodoRepository>.value(value: todo),
          RepositoryProvider<FinanceRepository>.value(value: finance),
        ],
        child: MaterialApp(
          localizationsDelegates: flutterMaterialDelegates,
          supportedLocales: appLocales,
          locale: const Locale('id'),
          home: NotificationsPage(clock: () => now),
        ),
      ),
    );
    await t.pump();
    await t.pump();
  }

  testWidgets('late, today and later each have their group, and opening marks it all read', (t) async {
    await show(
      t,
      events: {'e1': lateEvent},
      lists: <String, List<TodoItem>>{
        'kerja': [
          TodoItem('Telat', due: DateTime(2026, 12, 3)),
          TodoItem('Kirim laporan', due: DateTime(2026, 12, 4), dueHasTime: false),
        ],
      },
      debts: const {'d1': Debt(who: 'Budi', dir: 'piutang', amount: 1000, at: '2026-12-01', due: '2026-12-06')},
    );

    expect(find.text('Terlambat'), findsOneWidget);
    expect(find.text('Hari ini'), findsOneWidget);
    expect(find.text('Akan datang'), findsOneWidget);
    expect(find.text('Rapat malam'), findsOneWidget);
    expect(find.text('Telat'), findsOneWidget);
    expect(find.text('Budi'), findsOneWidget);

    final seen = await const ReminderStore().seen();
    expect(seen.length, 4, reason: 'every reminder on the page is now read');
  });

  testWidgets('nothing due says so and marks nothing', (t) async {
    await show(t);
    expect(find.text('Semua beres'), findsOneWidget);
    expect(await const ReminderStore().seen(), isEmpty);
  });
}
