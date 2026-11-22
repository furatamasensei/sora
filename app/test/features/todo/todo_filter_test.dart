import 'package:flutter_test/flutter_test.dart';
import 'package:yui_companion/core/load_status.dart';
import 'package:yui_companion/features/todo/data/todo_filter.dart';
import 'package:yui_companion/features/todo/data/todo_item.dart';
import 'package:yui_companion/features/todo/bloc/todo_lists_cubit.dart';

import 'todo_cubit_test.dart' show fakeRepo;

void main() {
  final now = DateTime(2026, 11, 22, 10);
  final yesterday = DateTime(2026, 11, 21, 9), today = DateTime(2026, 11, 22, 18), in5 = DateTime(2026, 11, 27), in9 = DateTime(2026, 12, 1);

  group('TodoFilter', () {
    test('empty matches everything', () {
      expect(const TodoFilter().isActive, isFalse);
      expect(const TodoFilter().matchesItem(const TodoItem('a'), now), isTrue);
    });

    test('tags: any of the chosen', () {
      const f = TodoFilter(tags: {'kerja', 'rumah'});
      expect(f.matchesItem(const TodoItem('a', tags: ['rumah']), now), isTrue);
      expect(f.matchesItem(const TodoItem('a', tags: ['hobi']), now), isFalse);
    });

    test('deadline: overdue, today, the next 7 days (open tasks only)', () {
      bool m(Due d, DateTime? due, {bool done = false}) => TodoFilter(due: d).matchesItem(TodoItem('a', due: due, done: done), now);
      expect([m(Due.overdue, yesterday), m(Due.overdue, today), m(Due.overdue, null)], [true, false, false]);
      expect([m(Due.today, today), m(Due.today, yesterday), m(Due.today, in5)], [true, false, false]);
      expect([m(Due.week, today), m(Due.week, in5), m(Due.week, in9), m(Due.week, yesterday)], [true, true, false, false]);
      expect(m(Due.overdue, yesterday, done: true), isFalse, reason: 'a done task is not late');
    });

    test('made by me or Sora', () {
      expect(const TodoFilter(by: By.sora).matchesItem(const TodoItem('a', by: 'sora'), now), isTrue);
      expect(const TodoFilter(by: By.sora).matchesItem(const TodoItem('a'), now), isFalse);
      expect(const TodoFilter(by: By.me).matchesItem(const TodoItem('a'), now), isTrue);
    });

    test('a list matches through itself, a task or a subtask', () {
      const f = TodoFilter(tags: {'kerja'});
      expect(f.matchesList(const [TodoItem('a')], const TodoMeta(tags: ['kerja']), now), isTrue);
      expect(f.matchesList(const [TodoItem('a', children: [TodoItem('b', tags: ['kerja'])])], null, now), isTrue);
      expect(f.matchesList(const [TodoItem('a')], null, now), isFalse);
    });
  });

  test('the overview shows only the lists that match; reset shows all', () async {
    final c = TodoListsCubit(fakeRepo({
      'kerjaan': [const TodoItem('laporan', tags: ['kerja'])],
      'belanja': [const TodoItem('susu')],
    }));
    await c.load();
    expect(c.state.status, LoadStatus.ready);
    c.setFilter(const TodoFilter(tags: {'kerja'}));
    expect(c.state.visible.map((e) => e.key), ['kerjaan']);
    c.setFilter(const TodoFilter());
    expect(c.state.visible.map((e) => e.key).toSet(), {'kerjaan', 'belanja'});
  });
}
