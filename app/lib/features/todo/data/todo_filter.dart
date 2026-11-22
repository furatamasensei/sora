import 'package:equatable/equatable.dart';

import 'todo_item.dart';

/// Which deadlines a filter keeps: late, due today, or due within the next 7 days.
enum Due { any, overdue, today, week }

/// Who made it: the account's owner or Sora.
enum By { any, me, sora }

/// What the to-do overview shows: lists that match through themselves, a task or a subtask. Empty = everything.
class TodoFilter extends Equatable {
  const TodoFilter({this.tags = const {}, this.due = Due.any, this.by = By.any});

  /// Any of these tags.
  final Set<String> tags;
  final Due due;
  final By by;

  bool get isActive => count > 0;

  /// How many filters are on (each tag counts).
  int get count => tags.length + (due == Due.any ? 0 : 1) + (by == By.any ? 0 : 1);

  TodoFilter copyWith({Set<String>? tags, Due? due, By? by}) => TodoFilter(tags: tags ?? this.tags, due: due ?? this.due, by: by ?? this.by);

  bool _matches(List<String> itemTags, DateTime? at, bool done, String? maker, DateTime now) {
    if (tags.isNotEmpty && !itemTags.any(tags.contains)) return false;
    if (by == By.sora && maker != 'sora') return false;
    if (by == By.me && maker == 'sora') return false;
    if (due == Due.any) return true;
    if (at == null || done) return false; // a done task is neither late nor coming up
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(at.year, at.month, at.day);
    return switch (due) {
      Due.overdue => day.isBefore(today),
      Due.today => day == today,
      Due.week => !day.isBefore(today) && day.difference(today).inDays < 7,
      Due.any => true,
    };
  }

  bool matchesItem(TodoItem i, DateTime now) => _matches(i.tags, i.due, i.done, i.by, now);

  bool matchesList(List<TodoItem> items, TodoMeta? meta, DateTime now) {
    if (!isActive) return true;
    if (meta != null && _matches(meta.tags, meta.due, items.isNotEmpty && items.every((i) => i.done), meta.by, now)) return true;
    bool any(List<TodoItem> l) => l.any((i) => matchesItem(i, now) || any(i.children));
    return any(items);
  }

  @override
  List<Object?> get props => [tags, due, by];
}
