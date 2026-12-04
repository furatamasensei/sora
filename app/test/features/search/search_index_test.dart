import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/agenda/data/agenda_event.dart';
import 'package:sora/features/chat/data/sessions_repository.dart';
import 'package:sora/features/finance/data/debt.dart';
import 'package:sora/features/finance/data/txn.dart';
import 'package:sora/features/notes/data/memo.dart';
import 'package:sora/features/search/data/search_index.dart';
import 'package:sora/features/todo/data/todo_item.dart';

void main() {
  test('folding ignores case and the accents above, and indices stay aligned', () {
    expect(fold('Café Crème'), 'cafe creme');
    expect(matchRanges('Café Crème', 'cafe'), [(0, 4)]);
    expect(matchRanges('Café Crème', 'CRÈME'), [(5, 10)]);
    expect(matchRanges('report', 'rep'), [(0, 3)]);
    expect(matchRanges('report', 'x'), isEmpty);
    expect(matchRanges('report', '  '), isEmpty, reason: 'an empty query matches nothing');
    expect(matchRanges('aa', 'a').length, 2, reason: 'every occurrence, for the highlight');
  });

  const sessions = [
    SessionSummary(id: 's1', title: 'Rapat anggaran', updated: 2, device: 'Pixel', searchText: 'rapat anggaran tolong susun'),
  ];
  final event = AgendaEvent(
    id: 'e1',
    title: 'Rapat tim',
    start: DateTime(2026, 12, 5, 10),
    end: DateTime(2026, 12, 5, 11),
    location: 'Kantor',
  );
  final lists = <String, List<TodoItem>>{
    'belanja': [
      TodoItem('Susu', desc: 'untuk rapat', children: const [TodoItem('Kopi rapat')]),
    ],
  };
  const memos = <String, Memo>{
    'k': Memo(title: 'Rapat besar', folder: true),
    'n': Memo(title: 'Catatan rapat', body: 'isi rapat', updated: 5),
  };
  final finance = FinData(
    txns: {
      't1': const Txn(type: 'out', amount: 25000, cat: 'Makan', at: '2026-12-04', merchant: 'Rapat kopi'),
    },
    debts: {'d1': const Debt(who: 'Budi', dir: 'piutang', amount: 1000, at: '2026-12-01', note: 'rapat')},
  );

  test('an empty query finds nothing', () {
    expect(searchAll('   ', sessions: sessions), isEmpty);
  });

  test('a query finds every kind, each group once, conversations last', () {
    final groups = searchAll(
      'rapat',
      sessions: sessions,
      events: {'e1': event},
      todoLists: lists,
      memos: memos,
      finance: finance,
    );
    expect(groups.map((g) => g.kind), [
      SearchKind.agenda,
      SearchKind.todo,
      SearchKind.note,
      SearchKind.finance,
      SearchKind.conversation,
    ]);
    expect(groups.first.hits.single.title, 'Rapat tim');
    expect(groups.first.hits.single.subtitle, 'Kantor');
  });

  test('a to-do subtask is its own result and carries its path', () {
    final todo = searchAll('kopi', todoLists: lists).single;
    expect(todo.hits.single.title, 'Kopi rapat');
    expect(todo.hits.single.list, 'belanja');
    expect(todo.hits.single.path, ['Susu', 'Kopi rapat']);
    expect(todo.hits.single.subtitle, 'belanja', reason: 'a task without a due date shows its list');
  });

  test('a folder is not a note result', () {
    final notes = searchAll('rapat', memos: memos).single;
    expect(notes.hits.map((h) => h.noteId), ['n']);
    expect(notes.hits.single.title, 'Catatan rapat');
  });

  test('money matches a receipt line as well as what was written on it', () {
    final food = searchAll('makan', finance: finance).single;
    expect(food.hits.single.title, 'Rapat kopi');
    expect(food.hits.single.subtitle, contains('Rp25.000'));
    final debt = searchAll('budi', finance: finance).single;
    expect(debt.hits.single.title, 'Budi');
  });

  test('a conversation matches words from its first line, and newer results come first', () {
    final older = SessionSummary(id: 's0', title: 'Lama', updated: 1, device: 'Pixel', searchText: 'rapat lama');
    final found = searchAll('rapat', sessions: [older, ...sessions]).single;
    expect(found.hits.map((h) => h.conversationId), ['s1', 's0']);
  });
}
