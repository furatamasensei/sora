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

  /// As kept on the device.
  Map<String, Object> toJson() => {'tags': tags.toList(), 'due': due.name, 'by': by.name};

  factory TodoFilter.fromJson(Object? v) {
    if (v is! Map) return const TodoFilter();
    return TodoFilter(
      tags: v['tags'] is List ? {for (final t in v['tags'] as List) '$t'} : const {},
      due: Due.values.asNameMap()[v['due']] ?? Due.any,
      by: By.values.asNameMap()[v['by']] ?? By.any,
    );
  }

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
    if (matchesMeta(items, meta, now)) return true;
    bool any(List<TodoItem> l) => l.any((i) => matchesItem(i, now) || any(i.children));
    return any(items);
  }

  /// The tasks of a list to show, with their original index (for actions on the full list): a task shows when it or
  /// one of its subtasks matches; a subtask when it or its task matches. A list matching through its own meta, or no
  /// filter at all, shows everything.
  List<(int, TodoItem)> visibleItems(List<TodoItem> items, {required bool listMatches, required DateTime now}) {
    if (!isActive || listMatches) return [for (final (i, t) in items.indexed) (i, t)];
    return [
      for (final (i, t) in items.indexed)
        if (matchesItem(t, now))
          (i, t)
        else if (t.children.any((c) => matchesItem(c, now)))
          (i, t.copyWith(children: [for (final c in t.children) if (matchesItem(c, now)) c])),
    ];
  }

  /// Whether a list matches through its own meta (deadline, tags, maker), not its tasks.
  bool matchesMeta(List<TodoItem> items, TodoMeta? meta, DateTime now) =>
      meta != null && _matches(meta.tags, meta.due, items.isNotEmpty && items.every((i) => i.done), meta.by, now);

  @override
  List<Object?> get props => [tags, due, by];
}
