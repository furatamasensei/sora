import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/features/agenda/data/agenda_event.dart';
import 'package:sora/features/agenda/data/agenda_repository.dart';
import 'package:sora/features/chat/data/sessions_repository.dart';
import 'package:sora/features/finance/data/finance_repository.dart';
import 'package:sora/features/finance/data/txn.dart';
import 'package:sora/features/notes/data/memo.dart';
import 'package:sora/features/notes/data/notes_repository.dart';
import 'package:sora/features/search/view/search_page.dart';
import 'package:sora/features/todo/data/todo_item.dart';
import 'package:sora/features/todo/data/todo_repository.dart';

class _Agenda extends Mock implements AgendaRepository {}

class _Todo extends Mock implements TodoRepository {}

class _Notes extends Mock implements NotesRepository {}

class _Finance extends Mock implements FinanceRepository {}

void main() {
  final event = AgendaEvent(
    id: 'e1',
    title: 'Rapat tim',
    start: DateTime(2026, 12, 5, 10),
    end: DateTime(2026, 12, 5, 11),
    location: 'Kantor',
  );
  const memos = <String, Memo>{
    'n1': Memo(title: 'Catatan rapat', body: 'isi', updated: 5),
    'n2': Memo(title: 'Café', body: 'kopi', updated: 4),
    'n3': Memo(title: 'Rapat 3', body: '', updated: 3),
    'n4': Memo(title: 'Rapat 4', body: '', updated: 2),
    'n5': Memo(title: 'Rapat 5', body: '', updated: 1),
    'n6': Memo(title: 'Rapat 6', body: '', updated: 0),
    'n7': Memo(title: 'Rapat 7', body: '', updated: -1),
  };

  Future<void> show(WidgetTester t) async {
    t.view.physicalSize = const Size(800, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final agenda = _Agenda();
    when(() => agenda.snapshot).thenReturn({'e1': event});
    final todo = _Todo();
    when(() => todo.snapshot).thenReturn((
      lists: <String, List<TodoItem>>{
        'kerja': [TodoItem('Laporan rapat', due: DateTime(2026, 12, 5))],
      },
      order: const <String>[],
      tags: const <String, String>{},
      meta: const <String, TodoMeta>{},
    ));
    final notes = _Notes();
    when(() => notes.snapshot).thenReturn(memos);
    final finance = _Finance();
    when(() => finance.snapshot).thenReturn(
      const FinData(txns: {'t1': Txn(type: 'out', amount: 25000, cat: 'Makan', at: '2026-12-04', merchant: 'Rapat kopi')}),
    );
    await t.pumpWidget(
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider<AgendaRepository>.value(value: agenda),
          RepositoryProvider<TodoRepository>.value(value: todo),
          RepositoryProvider<NotesRepository>.value(value: notes),
          RepositoryProvider<FinanceRepository>.value(value: finance),
        ],
        child: MaterialApp(
          localizationsDelegates: flutterMaterialDelegates,
          supportedLocales: appLocales,
          locale: const Locale('id'),
          home: SearchPage(sessions: () async => const <SessionSummary>[]),
        ),
      ),
    );
    await t.pump();
  }

  testWidgets('typing shows one group per kind, the matched words highlighted', (t) async {
    await show(t);
    await t.enterText(find.byType(TextField), 'rapat');
    await t.pump();

    expect(find.textContaining('Agenda · 1'), findsOneWidget);
    expect(find.textContaining('To-do · 1'), findsOneWidget);
    expect(find.textContaining('Catatan · 6'), findsOneWidget);
    expect(find.textContaining('Keuangan · 1'), findsOneWidget);
    expect(find.text('Rapat tim', findRichText: true), findsOneWidget);
    expect(find.text('Laporan rapat', findRichText: true), findsOneWidget);
    expect(find.text('Rapat kopi', findRichText: true), findsOneWidget);
  });

  testWidgets('a group shows five rows until "see all", then every one', (t) async {
    await show(t);
    await t.enterText(find.byType(TextField), 'rapat');
    await t.pump();
    expect(find.text('Rapat 7', findRichText: true), findsNothing, reason: 'the sixth note is behind the button');
    expect(find.text('Lihat semua (6)'), findsOneWidget);

    await t.tap(find.text('Lihat semua (6)'));
    await t.pump();
    expect(find.text('Rapat 7', findRichText: true), findsOneWidget);
    expect(find.text('Tampilkan lebih sedikit'), findsOneWidget);
  });

  testWidgets('an accented word is found without the accent, and nothing found is said', (t) async {
    await show(t);
    await t.enterText(find.byType(TextField), 'cafe');
    await t.pump();
    expect(find.text('Café', findRichText: true), findsOneWidget);

    await t.enterText(find.byType(TextField), 'zzz');
    await t.pump();
    expect(find.text('Tidak ada hasil'), findsOneWidget);
  });

  testWidgets('an empty field asks for a query instead of showing results', (t) async {
    await show(t);
    expect(find.text('Cari di Sora'), findsOneWidget);
    expect(find.byType(ListTile), findsNothing);
  });
}
