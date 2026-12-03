import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/agenda/data/agenda_event.dart';
import 'package:sora/features/finance/data/debt.dart';
import 'package:sora/features/reminders/data/reminder.dart';
import 'package:sora/features/todo/data/todo_item.dart';

void main() {
  final now = DateTime(2026, 12, 4, 9);

  AgendaEvent event(String id, DateTime start, {bool allDay = false, int hours = 1, String location = ''}) => AgendaEvent(
    id: id,
    title: 'Rapat $id',
    start: start,
    end: start.add(Duration(hours: hours)),
    allDay: allDay,
    location: location,
  );

  Debt debt(String who, String? due, {int paid = 0}) => Debt(
    who: who,
    dir: 'piutang',
    amount: 1000,
    at: '2026-12-01',
    due: due,
    pays: [if (paid > 0) Payment(id: 'p', amount: paid, at: '2026-12-02')],
  );

  test('an agenda event starting in the next day is a reminder; later ones are not', () {
    final r = buildReminders(
      now: now,
      events: {
        'a': event('a', DateTime(2026, 12, 4, 14)),
        'b': event('b', DateTime(2026, 12, 5, 12)),
        'c': event('c', DateTime(2026, 12, 6, 9)),
      },
    );
    expect(r.map((x) => x.eventId), ['a', 'b']);
    expect(r.every((x) => x.kind == ReminderKind.agenda), isTrue);
    expect(r.first.bucketAt(now), ReminderBucket.today);
    expect(r.last.bucketAt(now), ReminderBucket.upcoming);
  });

  test('an all-day event today is today, not late', () {
    final r = buildReminders(
      now: now,
      events: {'a': event('a', DateTime(2026, 12, 4), allDay: true, hours: 24)},
    );
    expect(r.single.overdue, isFalse);
    expect(r.single.bucketAt(now), ReminderBucket.today);
  });

  test('an event that started yesterday and is still going is late', () {
    final r = buildReminders(
      now: now,
      events: {'a': event('a', DateTime(2026, 12, 3, 20), hours: 20)},
    );
    expect(r.single.overdue, isTrue);
    expect(r.single.bucketAt(now), ReminderBucket.overdue);
  });

  test('to-dos due today or before; done ones and later ones stay out', () {
    final lists = <String, List<TodoItem>>{
      'kerja': [
        TodoItem('Laporan', due: DateTime(2026, 12, 4, 8)),
        TodoItem('Besok', due: DateTime(2026, 12, 5)),
        TodoItem('Selesai', done: true, due: DateTime(2026, 12, 4, 6)),
        TodoItem('Kemarin', due: DateTime(2026, 12, 3, 10)),
        TodoItem('Induk', children: [TodoItem('Anak', due: DateTime(2026, 12, 4), dueHasTime: false)]),
      ],
    };
    final r = buildReminders(now: now, todoLists: lists).where((x) => x.kind == ReminderKind.todo).toList();
    expect(r.map((x) => x.title), ['Kemarin', 'Laporan', 'Anak']);
    expect(r.first.overdue, isTrue);
    expect(r[1].overdue, isTrue, reason: '08:00 has passed');
    expect(r[2].overdue, isFalse, reason: 'an all-day task today is not late yet');
    expect(r[2].path, ['Induk', 'Anak']);
    expect(r[1].subtitle, 'kerja');
  });

  test('debts due in three days or late; settled ones and far ones stay out', () {
    final r = buildReminders(
      now: now,
      debts: {
        'a': debt('Budi', '2026-12-07'),
        'b': debt('Sari', '2026-12-08'),
        'c': debt('Joko', '2026-12-01'),
        'd': debt('Ani', '2026-12-04', paid: 1000),
        'e': debt('Tanpa tanggal', null),
      },
    );
    expect(r.map((x) => x.title), ['Joko', 'Budi']);
    expect(r.first.overdue, isTrue);
    expect(r.last.bucketAt(now), ReminderBucket.upcoming);
  });

  test('ids are stable for the same item and due, and late items come first', () {
    final first = buildReminders(now: now, todoLists: {'k': [TodoItem('Satu', due: DateTime(2026, 12, 4, 7))]});
    final again = buildReminders(now: now.add(const Duration(minutes: 5)), todoLists: {'k': [TodoItem('Satu', due: DateTime(2026, 12, 4, 7))]});
    expect(again.single.id, first.single.id);
    final mixed = buildReminders(
      now: now,
      events: {'a': event('a', DateTime(2026, 12, 4, 14))},
      todoLists: {'k': [TodoItem('Telat', due: DateTime(2026, 12, 2))]},
      debts: {'d': debt('Budi', '2026-12-06')},
    );
    expect(mixed.map((x) => x.title), ['Telat', 'Rapat a', 'Budi']);
  });
}
