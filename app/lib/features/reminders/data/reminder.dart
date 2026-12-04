// What needs the owner's attention, from the stores already in memory: agenda events starting in the next day,
// to-dos due today or late, and debts due in the next three days or late (pure, so it is tested without a screen).
import 'package:equatable/equatable.dart';

import '../../agenda/data/agenda_repository.dart';
import '../../finance/data/debt.dart';
import '../../todo/bloc/todo_lists_cubit.dart' show inboxList;
import '../../todo/data/todo_item.dart';

enum ReminderKind { agenda, todo, debt }

/// Where a reminder sorts: late, today, or later.
enum ReminderBucket { overdue, today, upcoming }

/// One thing to act on. [id] is stable for the same item and the same due time, so "read" survives a reload.
class Reminder extends Equatable {
  const Reminder({
    required this.id,
    required this.kind,
    required this.title,
    this.subtitle = '',
    required this.at,
    required this.overdue,
    this.list,
    this.path = const [],
    this.eventId,
  });

  final String id;
  final ReminderKind kind;
  final String title;

  /// The event's place or note; the to-do's list; the debt's note. Empty when there is none.
  final String subtitle;

  /// When it is due (an all-day item at its day's midnight).
  final DateTime at;
  final bool overdue;

  final String? list;
  final List<String> path;
  final String? eventId;

  ReminderBucket bucketAt(DateTime now) {
    if (overdue) return ReminderBucket.overdue;
    final today = DateTime(now.year, now.month, now.day);
    return DateTime(at.year, at.month, at.day) == today ? ReminderBucket.today : ReminderBucket.upcoming;
  }

  @override
  List<Object?> get props => [id, kind, title, subtitle, at, overdue, list, path, eventId];
}

const _day = Duration(days: 1);

bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

/// The reminders [now] calls for, most urgent first: late ones by how late, then today's, then what is coming.
List<Reminder> buildReminders({
  required DateTime now,
  AgendaEvents events = const {},
  TodoLists todoLists = const {},
  Map<String, Debt> debts = const {},
}) {
  final today = DateTime(now.year, now.month, now.day);
  final horizon = now.add(const Duration(hours: 24));
  final out = <Reminder>[];

  for (final e in events.values) {
    final end = e.end.isAfter(e.start) ? e.end : e.start.add(const Duration(hours: 1));
    final day = DateTime(e.start.year, e.start.month, e.start.day);
    final soon = e.start.isAfter(now) && e.start.isBefore(horizon);
    final ongoing = !e.start.isAfter(now) && end.isAfter(now);
    if (!soon && !ongoing) continue;
    final late = ongoing && day.isBefore(today);
    out.add(
      Reminder(
        id: 'a:${e.id}:${e.start.millisecondsSinceEpoch}',
        kind: ReminderKind.agenda,
        title: e.title,
        subtitle: e.location.isNotEmpty ? e.location : _firstLine(e.desc),
        at: e.start,
        overdue: late,
        eventId: e.id,
      ),
    );
  }

  void walk(String list, List<TodoItem> items, List<String> path) {
    for (final item in items) {
      final here = [...path, item.text];
      final due = item.due;
      if (due != null && !item.done) {
        final day = DateTime(due.year, due.month, due.day);
        if (day.isBefore(today) || _sameDay(day, today)) {
          out.add(
            Reminder(
              id: 't:$list:${here.join('/')}:${item.dueText}',
              kind: ReminderKind.todo,
              title: item.text,
              subtitle: list == inboxList ? '' : list,
              at: due,
              overdue: day.isBefore(today) || (item.dueHasTime && due.isBefore(now)),
              list: list,
              path: here,
            ),
          );
        }
      }
      walk(list, item.children, here);
    }
  }

  for (final MapEntry(key: list, value: items) in todoLists.entries) {
    walk(list, items, const []);
  }

  final debtHorizon = today.add(_day * 3);
  for (final MapEntry(key: id, value: d) in debts.entries) {
    final due = d.due == null ? null : DateTime.tryParse(d.due!);
    if (d.settled || due == null) continue;
    final day = DateTime(due.year, due.month, due.day);
    if (day.isAfter(debtHorizon)) continue;
    out.add(
      Reminder(
        id: 'd:$id:${d.due}',
        kind: ReminderKind.debt,
        title: d.who,
        subtitle: d.note ?? '',
        at: day,
        overdue: day.isBefore(today),
      ),
    );
  }

  out.sort((a, b) {
    final bucket = _rank(a, now).compareTo(_rank(b, now));
    return bucket != 0 ? bucket : a.at.compareTo(b.at);
  });
  return out;
}

int _rank(Reminder r, DateTime now) => switch (r.bucketAt(now)) {
  ReminderBucket.overdue => 0,
  ReminderBucket.today => 1,
  ReminderBucket.upcoming => 2,
};

String _firstLine(String text) => text.split('\n').first.trim();
