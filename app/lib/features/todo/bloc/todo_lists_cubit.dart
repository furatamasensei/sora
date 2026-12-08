import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/load_status.dart';
import '../../../core/watch_changes.dart';
import '../data/todo_filter.dart';
import '../data/todo_item.dart';
import '../data/todo_repository.dart';

/// The main to-do: tasks added without naming a list (Sora's default), shown at the top level, not as a list card.
/// Same name as core's `lists::INBOX`.
const inboxList = '_inbox';

class TodoListsState extends Equatable {
  const TodoListsState({this.lists = const {}, this.status = LoadStatus.loading, this.stale = false, this.created, this.open, this.order = const [], this.tags = const {}, this.meta = const {}, this.filter = const TodoFilter()});
  final TodoLists lists;
  final LoadStatus status;

  /// Shown from the cache: the server could not be reached.
  final bool stale;

  /// A list just made here: shown (expanded) while still empty.
  final String? created;

  /// The one list shown open (an accordion: opening one closes the other).
  final String? open;

  /// The lists' order as arranged; lists not in it follow, as the server has them.
  final List<String> order;

  /// The account's tags and their colours (name -> `#RRGGBB`).
  final Map<String, String> tags;

  /// Each parent list's own deadline and tags.
  final Map<String, TodoMeta> meta;

  /// What the overview is narrowed to (the app bar's filter).
  final TodoFilter filter;

  /// Lists with something in them (an empty one is a deleted one), and the one just made.
  List<MapEntry<String, List<TodoItem>>> get visible {
    final now = DateTime.now();
    final all = [
      ...lists.entries.where((e) => e.key != inboxList && e.value.isNotEmpty && filter.matchesList(e.value, meta[e.key], now)),
      if (created != null && (lists[created] ?? const []).isEmpty) MapEntry(created!, const <TodoItem>[]),
    ];
    int rank(String n) => order.contains(n) ? order.indexOf(n) : order.length;
    return [...all]..sort((a, b) => rank(a.key).compareTo(rank(b.key)));
  }

  /// Whether a list is fully done (which tab it is in).
  static bool allDone(List<TodoItem> items) => items.isNotEmpty && items.every((i) => i.done);

  /// Whether a tab has anything: fully done lists, else the ones with something open (a new empty list counts).
  bool hasAny({required bool done}) => visible.any((e) => allDone(e.value) == done) || inbox.any((i) => i.done == done);

  /// The main to-do's tasks (top-level cards).
  List<TodoItem> get inbox => lists[inboxList] ?? const [];

  TodoListsState copyWith({TodoLists? lists, LoadStatus? status, bool? stale, String? Function()? created, String? Function()? open, List<String>? order, Map<String, String>? tags, Map<String, TodoMeta>? meta, TodoFilter? filter}) =>
      TodoListsState(
        lists: lists ?? this.lists,
        status: status ?? this.status,
        stale: stale ?? this.stale,
        created: created != null ? created() : this.created,
        open: open != null ? open() : this.open,
        order: order ?? this.order,
        tags: tags ?? this.tags,
        meta: meta ?? this.meta,
        filter: filter ?? this.filter,
      );

  @override
  List<Object?> get props => [lists, status, stale, created, open, order, tags, meta, filter];
}

/// The overview of all to-do lists: shows what is known at once, then the server's copy.
class TodoListsCubit extends Cubit<TodoListsState> {
  /// Starts from what the repository already knows (the prefetch), so the page's first frame has data: no loading.
  TodoListsCubit(this._repo) : super(_first(_repo)) {
    _changesSub = watchChanges(() => _repo.changes, _syncFromSnapshot);
  }
  static TodoListsState _first(TodoRepository r) {
    final s = r.snapshot;
    return s == null
        ? TodoListsState(filter: r.filter)
        : TodoListsState(lists: s.lists, status: LoadStatus.ready, order: s.order, tags: s.tags, meta: s.meta, filter: r.filter);
  }
  final TodoRepository _repo;
  StreamSubscription<void>? _changesSub;

  void _syncFromSnapshot() {
    if (isClosed) return;
    final s = _repo.snapshot;
    if (s == null) return;
    emit(state.copyWith(lists: s.lists, status: LoadStatus.ready, stale: false, order: s.order, tags: s.tags, meta: s.meta));
  }

  Future<void> load({bool force = false}) async {
    unawaited((force ? _repo.order(force: true) : _repo.order()).then((o) => isClosed || o.isEmpty ? null : emit(state.copyWith(order: o))));
    unawaited((force ? _repo.tags(force: true) : _repo.tags()).then((t) => isClosed || t == state.tags ? null : emit(state.copyWith(tags: t))));
    unawaited((force ? _repo.meta(force: true) : _repo.meta()).then((m) => isClosed || m == state.meta ? null : emit(state.copyWith(meta: m))));
    TodoLists? cached;
    // Only read disk cache when initial state was not already seeded from memory snapshot.
    if (!force && state.status != LoadStatus.ready) {
      final (c, order, tags, meta) = (await _repo.cached(), await _repo.cachedOrder(), await _repo.cachedTags(), await _repo.cachedMeta());
      cached = c;
      if (cached != null && !isClosed) {
        emit(state.copyWith(
          lists: cached,
          status: LoadStatus.ready,
          stale: true,
          order: state.order.isEmpty ? order : null,
          tags: state.tags.isEmpty ? tags : null,
          meta: state.meta.isEmpty ? meta : null,
        ));
      }
    }
    final fresh = await (force ? _repo.fetch(force: true) : _repo.fetch());
    if (isClosed) return;
    if (fresh == null) {
      final hasData = cached != null || state.status == LoadStatus.ready;
      emit(state.copyWith(status: hasData ? LoadStatus.ready : LoadStatus.failed, stale: hasData));
    } else {
      emit(state.copyWith(lists: fresh.lists, status: LoadStatus.ready, stale: fresh.stale, created: () => null));
    }
  }

  @override
  Future<void> close() {
    _changesSub?.cancel();
    return super.close();
  }

  /// Shown at once and kept on the device, so it is still there next time.
  void setFilter(TodoFilter f) {
    emit(state.copyWith(filter: f));
    unawaited(_repo.saveFilter(f));
  }

  /// A list changed on its card: the page's copy follows (which tab it is in).
  void changed(String name, List<TodoItem> items) => emit(state.copyWith(lists: {...state.lists, name: items}));

  /// A new list (a parent todo): shown at once, expanded, so its first task can be typed.
  /// It may carry its own deadline and tags, like a task.
  Future<bool> create(String name, {DateTime? due, bool withTime = true, List<String> tags = const []}) async {
    final entry = TodoMeta(due: due, dueHasTime: withTime, tags: tags);
    final next = entry.isEmpty ? ({...state.meta}..remove(name)) : {...state.meta, name: entry};
    emit(state.copyWith(created: () => name, open: () => name, meta: next));
    if (entry.isEmpty) return true;
    return _repo.saveMeta(next);
  }

  /// A list's own deadline, tags, description or attachments changed on its page: shown at once, saved to the account.
  Future<bool> setMeta(String name, TodoMeta entry) {
    final next = entry.isEmpty ? ({...state.meta}..remove(name)) : {...state.meta, name: entry};
    emit(state.copyWith(meta: next));
    return _repo.saveMeta(next);
  }

  /// A new tag (or a new colour for an existing name).
  Future<bool> createTag(String name, String color) => _saveTags({...state.tags, name: color});

  /// A known tag's colour; false for an unknown name.
  Future<bool> recolorTag(String name, String color) async =>
      state.tags.containsKey(name) ? _saveTags({...state.tags, name: color}) : false;

  Future<bool> _saveTags(Map<String, String> next) async {
    final old = state.tags;
    emit(state.copyWith(tags: next));
    final ok = await _repo.saveTags(next);
    if (!ok && !isClosed) emit(state.copyWith(tags: old));
    return ok;
  }

  /// Deletes a tag: its colour goes, and every task loses it (the server's copy changes too).
  Future<bool> deleteTag(String name) async {
    final ok = await _repo.deleteTag(name);
    if (!ok || isClosed) return ok;
    final meta = {
      for (final e in state.meta.entries) e.key: e.value.copyWith(tags: e.value.tags.where((t) => t != name).toList()),
    };
    emit(
      state.copyWith(
        tags: {...state.tags}..remove(name),
        meta: meta,
        lists: {
          for (final e in state.lists.entries)
            e.key: [
              for (final i in e.value)
                i.tags.contains(name) ? i.copyWith(tags: i.tags.where((t) => t != name).toList()) : i,
            ],
        },
      ),
    );
    await _repo.saveMeta(meta);
    return true;
  }

  /// Moves a list within a tab (`tab`: its lists in order; `from`/`to` positions in it, `to` as it ends up). The other
  /// tab's lists keep their places; the order is saved for every device.
  Future<void> reorder(List<String> tab, int from, int to) async {
    final moved = [...tab];
    moved.insert(to, moved.removeAt(from));
    final all = state.visible.map((e) => e.key).toList();
    var k = 0;
    final next = [for (final n in all) tab.contains(n) ? moved[k++] : n]; // the tab's slots, refilled in the new order
    emit(state.copyWith(order: next));
    await _repo.saveOrder(next); // shortcut: a failed save is not retried, the next load shows the old order; queue it if that shows up
  }

  /// Opens `name` (closing the open one), or closes it when it is the open one.
  void toggle(String name) => emit(state.copyWith(open: () => state.open == name ? null : name));
}
