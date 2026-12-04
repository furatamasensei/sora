import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/reminders/data/todo_reminders.dart';
import 'package:sora/features/todo/data/todo_item.dart';

void main() {
  final now = DateTime(2026, 12, 4, 14, 30);

  List<TodoReminder> plan(List<TodoItem> items, {String list = 'kerja'}) => planTodoReminders({list: items}, now);

  test('a task with a time is due at that time; a later day keeps its own time', () {
    final r = plan([
      TodoItem('Rapat', due: DateTime(2026, 12, 4, 16)),
      TodoItem('Besok', due: DateTime(2026, 12, 5, 9, 15)),
    ]);
    expect(r.map((x) => x.when), [DateTime(2026, 12, 4, 16), DateTime(2026, 12, 5, 9, 15)]);
    expect(r.first.title, 'Rapat');
  });

  test('an all-day task is due at 08:00 on its day', () {
    final r = plan([TodoItem('Setoran', due: DateTime(2026, 12, 5), dueHasTime: false)]);
    expect(r.single.when, DateTime(2026, 12, 5, 8));
  });

  test('a task due today whose time has passed is reminded a minute from now', () {
    final r = plan([TodoItem('Pagi', due: DateTime(2026, 12, 4, 8))]);
    expect(r.single.when, now.add(const Duration(minutes: 1)));
  });

  test('done tasks, tasks without a due date and past days get nothing', () {
    expect(
      plan([
        TodoItem('Selesai', done: true, due: DateTime(2026, 12, 4, 16)),
        const TodoItem('Tanpa tanggal'),
        TodoItem('Kemarin', due: DateTime(2026, 12, 3, 9)),
      ]),
      isEmpty,
    );
  });

  test('a subtask gets its own reminder, and ids stay apart', () {
    final r = plan([
      TodoItem('Induk', children: [TodoItem('Anak', due: DateTime(2026, 12, 5))]),
      TodoItem('Lain', due: DateTime(2026, 12, 5)),
    ]);
    expect(r.length, 2);
    expect(r.map((x) => x.id).toSet().length, 2);
    expect(r.first.body, contains('05/12/2026'));
    expect(plan([TodoItem('Lain', due: DateTime(2026, 12, 5))]).single.id, r.last.id, reason: 'same task, same id');
  });
}
