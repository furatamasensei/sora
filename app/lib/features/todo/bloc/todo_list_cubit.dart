import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../calendar/data/calendar_repository.dart';
import '../data/todo_item.dart';
import '../data/todo_repository.dart';

class TodoListState extends Equatable {
  const TodoListState({this.items = const [], this.message, this.messageId = 0, this.deleted = false});
  final List<TodoItem> items;

  /// A one-shot note for the user (a failed save, a reminder that needs the calendar); `messageId` tells repeats apart.
  final String? message;
  final int messageId;

  /// The whole list was deleted: its card goes away.
  final bool deleted;

  TodoListState copyWith({List<TodoItem>? items, String? message, bool? deleted}) => TodoListState(
    items: items ?? this.items,
    message: message,
    messageId: message == null ? messageId : messageId + 1,
    deleted: deleted ?? this.deleted,
  );

  @override
  List<Object?> get props => [items, message, messageId, deleted];
}

/// One list. Every change shows at once (optimistic) and is saved to the server's latest copy, matched by item text;
/// a failed save puts the list back as it was.
class TodoListCubit extends Cubit<TodoListState> {
  TodoListCubit({required this._repo, required this._calendar, required this.name, List<TodoItem> items = const []})
    : super(TodoListState(items: items));

  final TodoRepository _repo;
  final CalendarRepository _calendar;
  final String name;

  static const saveFailed = 'Gagal menyimpan ke server';
  static const needCalendar = 'Tenggat disimpan. Hubungkan Google Calendar di Perangkat & izin untuk pengingatnya.';

  Future<void> load() async {
    final cached = await _repo.cached();
    if (cached != null && !isClosed) emit(state.copyWith(items: cached[name] ?? const []));
    final fresh = await _repo.fetch();
    if (fresh == null || isClosed) return;
    _confirmed = fresh.lists[name] ?? const [];
    emit(state.copyWith(items: _confirmed));
  }

  /// Saves run one after another (quick taps land in order), and the server's copy is shown only once none is left
  /// waiting, so the screen never jumps back to an older tap.
  Future<void> _saves = Future.value();
  int _waiting = 0;
  List<TodoItem> _confirmed = const [];

  /// Shows `local` now, saves `change` on the server's copy; a failed save puts back the last saved copy.
  Future<bool> _apply(List<TodoItem> local, List<TodoItem> Function(List<TodoItem>) change) async {
    if (_waiting == 0) _confirmed = state.items; // nothing in flight: what shows is what the server has
    emit(state.copyWith(items: local));
    _waiting++;
    final save = _saves.then((_) => _repo.update(name, change));
    _saves = save.then((_) {}, onError: (_) {});
    final saved = await save.catchError((_) => null);
    _waiting--;
    if (saved != null) _confirmed = saved;
    if (isClosed) return saved != null;
    if (saved == null) {
      emit(state.copyWith(items: _confirmed, message: saveFailed));
      return false;
    }
    if (_waiting == 0) emit(state.copyWith(items: saved));
    return true;
  }

  /// A copy from elsewhere (the page's refresh); ignored while a change here is still saving or when it is the same.
  void sync(List<TodoItem> items) {
    if (_waiting == 0 && !isClosed && items != state.items) emit(state.copyWith(items: items));
  }

  static List<TodoItem> _map(List<TodoItem> l, String text, TodoItem Function(TodoItem) f) => [for (final i in l) i.text == text ? f(i) : i];

  Future<void> add(String text, {DateTime? due, bool withTime = true, List<String> tags = const []}) async {
    final t = text.trim();
    if (t.isEmpty) return;
    TodoItem make() => TodoItem(t, due: due, dueHasTime: withTime, tags: tags);
    final ok = await _apply([...state.items, make()], (l) => [...l, make()]);
    if (!ok || due == null || !withTime) return;
    final reminded = await _calendar.remind(t, due);
    if (!reminded && !isClosed) emit(state.copyWith(message: needCalendar));
  }

  /// A new subtask under [parent] (one level only).
  Future<void> addSub(TodoItem parent, String text, {DateTime? due, bool withTime = true, List<String> tags = const []}) async {
    final t = text.trim();
    if (t.isEmpty) return;
    TodoItem make() => TodoItem(t, due: due, dueHasTime: withTime, tags: tags);
    List<TodoItem> put(List<TodoItem> l) => [
      for (final i in l) i.text == parent.text ? i.copyWith(children: [...i.children, make()]) : i,
    ];
    final ok = await _apply(put(state.items), put);
    if (!ok || due == null || !withTime) return;
    final reminded = await _calendar.remind(t, due);
    if (!reminded && !isClosed) emit(state.copyWith(message: needCalendar));
  }

  /// Changes one subtask under [parent] (matched by text, like top-level items).
  Future<bool> _sub(TodoItem parent, TodoItem child, TodoItem Function(TodoItem) f) {
    List<TodoItem> put(List<TodoItem> l) => [
      for (final i in l)
        if (i.text == parent.text)
          i.copyWith(children: [for (final c in i.children) c.text == child.text ? f(c) : c])
        else
          i,
    ];
    return _apply(put(state.items), put);
  }

  Future<void> toggleSub(TodoItem parent, TodoItem child) => _sub(parent, child, (c) => c.copyWith(done: !c.done));

  Future<void> renameSub(TodoItem parent, TodoItem child, String to) async {
    final t = to.trim();
    if (t.isEmpty || t == child.text) return;
    await _sub(parent, child, (c) => c.copyWith(text: t));
  }

  Future<void> setTagsSub(TodoItem parent, TodoItem child, List<String> tags) =>
      _sub(parent, child, (c) => c.copyWith(tags: tags));

  Future<void> setDueSub(TodoItem parent, TodoItem child, DateTime? at, {bool withTime = true}) async {
    final ok = await _sub(parent, child, (c) => c.copyWith(due: () => at, dueHasTime: withTime));
    if (!ok || at == null || !withTime) return;
    final reminded = await _calendar.remind(child.text, at);
    if (!reminded && !isClosed) emit(state.copyWith(message: needCalendar));
  }

  Future<void> removeSub(TodoItem parent, TodoItem child) {
    List<TodoItem> put(List<TodoItem> l) => [
      for (final i in l)
        if (i.text == parent.text) i.copyWith(children: i.children.where((c) => c.text != child.text).toList()) else i,
    ];
    return _apply(put(state.items), put);
  }

  /// Changes the item at [path] (its own text last, ancestors' texts before it) on both copies.
  static List<TodoItem> _changeAt(List<TodoItem> l, List<String> path, TodoItem Function(TodoItem) f) {
    if (path.isEmpty) return l;
    return [
      for (final i in l)
        if (i.text != path.first)
          i
        else if (path.length == 1)
          f(i)
        else
          i.copyWith(children: _changeAt(i.children, path.sublist(1), f)),
    ];
  }

  Future<bool> changeAt(List<String> path, TodoItem Function(TodoItem) f) =>
      _apply(_changeAt(state.items, path, f), (l) => _changeAt(l, path, f));

  Future<bool> toggleAt(List<String> path) => changeAt(path, (i) => i.copyWith(done: !i.done));

  Future<void> renameAt(List<String> path, String to) async {
    final t = to.trim();
    if (t.isEmpty) return;
    await changeAt(path, (i) => i.copyWith(text: t));
  }

  Future<void> setTagsAt(List<String> path, List<String> tags) => changeAt(path, (i) => i.copyWith(tags: tags));

  Future<void> setDueAt(List<String> path, DateTime? at, {bool withTime = true}) async {
    final ok = await changeAt(path, (i) => i.copyWith(due: () => at, dueHasTime: withTime));
    if (!ok || at == null || !withTime) return;
    final reminded = await _calendar.remind(path.last, at);
    if (!reminded && !isClosed) emit(state.copyWith(message: needCalendar));
  }

  /// The task's description, trimmed; empty removes it.
  Future<bool> setDescAt(List<String> path, String desc) => changeAt(path, (i) => i.copyWith(desc: desc.trim()));

  Future<bool> addAttachmentAt(List<String> path, TodoAttachment a) =>
      changeAt(path, (i) => i.copyWith(attachments: [...i.attachments, a]));

  Future<bool> removeAttachmentAt(List<String> path, TodoAttachment a) =>
      changeAt(path, (i) => i.copyWith(attachments: i.attachments.where((x) => x != a).toList()));

  Future<void> removeAt(List<String> path) {
    final parent = path.sublist(0, path.length - 1);
    List<TodoItem> put(List<TodoItem> l) => parent.isEmpty
        ? l.where((i) => i.text != path.last).toList()
        : _changeAt(l, parent, (p) => p.copyWith(children: p.children.where((c) => c.text != path.last).toList()));
    return _apply(put(state.items), put);
  }

  Future<void> restoreAt(List<String> parentPath, TodoItem item, int index) {
    List<TodoItem> put(List<TodoItem> l) {
      if (parentPath.isEmpty) return l.any((i) => i.text == item.text) ? l : ([...l]..insert(index.clamp(0, l.length), item));
      return _changeAt(l, parentPath, (p) {
        if (p.children.any((c) => c.text == item.text)) return p;
        return p.copyWith(children: [...p.children]..insert(index.clamp(0, p.children.length), item));
      });
    }

    return _apply(put(state.items), put);
  }

  /// Marks a task and all its subtasks (one level) done, or not done.
  Future<void> setAllSub(TodoItem parent, bool done) {
    List<TodoItem> put(List<TodoItem> l) => [
      for (final i in l)
        if (i.text == parent.text)
          i.copyWith(done: done, children: [for (final c in i.children) c.copyWith(done: done)])
        else
          i,
    ];
    return _apply(put(state.items), put);
  }

  /// Moves a subtask within its own parent (positions as `onReorderItem` gives them).
  Future<void> reorderSub(TodoItem parent, int from, int to) {
    List<TodoItem> move(List<TodoItem> l) => [
      for (final i in l)
        if (i.text == parent.text)
          i.copyWith(
            children: () {
              final out = [...i.children];
              out.insert(to.clamp(0, out.length), out.removeAt(from));
              return out;
            }(),
          )
        else
          i,
    ];
    return _apply(move(state.items), move);
  }

  Future<void> toggle(TodoItem item) =>
      _apply(_map(state.items, item.text, (i) => i.copyWith(done: !i.done)), (l) => _map(l, item.text, (i) => i.copyWith(done: !item.done)));

  /// Marks every item done (or, with false, not done), including any added elsewhere meanwhile.
  Future<void> setAllDone(bool done) =>
      _apply([for (final i in state.items) i.copyWith(done: done)], (l) => [for (final i in l) i.copyWith(done: done)]);

  Future<void> rename(TodoItem item, String to) async {
    final t = to.trim();
    if (t.isEmpty || t == item.text) return;
    await _apply(_map(state.items, item.text, (i) => i.copyWith(text: t)), (l) => _map(l, item.text, (i) => i.copyWith(text: t)));
  }

  Future<void> remove(TodoItem item) => _apply([...state.items]..remove(item), (l) => l.where((i) => i.text != item.text).toList());

  /// Puts a removed item back at `index` (an undo); not twice if it is already there.
  Future<void> restore(TodoItem item, int index) async {
    if (state.items.any((i) => i.text == item.text)) return;
    List<TodoItem> put(List<TodoItem> l) =>
        l.any((i) => i.text == item.text) ? l : ([...l]..insert(index.clamp(0, l.length), item));
    await _apply(put(state.items), put);
  }

  /// Moves item `from` to index `to` (in the list as it ends up, like `onReorderItem` gives it).
  Future<void> reorder(int from, int to) async {
    final local = [...state.items];
    final moved = local.removeAt(from);
    local.insert(to, moved);
    await _apply(local, (l) {
      final x = l.where((i) => i.text == moved.text).firstOrNull;
      if (x == null) return l;
      final out = [...l]..remove(x);
      return out..insert(to.clamp(0, out.length), x);
    });
  }

  /// Sets (or clears, with null) an item's due date; a due time also puts a reminder in Google Calendar.
  Future<void> setDue(TodoItem item, DateTime? at, {bool withTime = true}) async {
    TodoItem f(TodoItem i) => i.copyWith(due: () => at, dueHasTime: withTime);
    final ok = await _apply(_map(state.items, item.text, f), (l) => _map(l, item.text, f));
    if (!ok || at == null || !withTime) return;
    final reminded = await _calendar.remind(item.text, at);
    if (!reminded && !isClosed) emit(state.copyWith(message: needCalendar));
  }

  /// Replaces an item's tags.
  Future<void> setTags(TodoItem item, List<String> tags) {
    TodoItem f(TodoItem i) => i.copyWith(tags: tags);
    return _apply(_map(state.items, item.text, f), (l) => _map(l, item.text, f));
  }

  Future<void> deleteList() async {
    final ok = await _repo.update(name, (_) => const []);
    if (isClosed) return;
    emit(ok == null ? state.copyWith(message: saveFailed) : state.copyWith(items: const [], deleted: true));
  }
}
