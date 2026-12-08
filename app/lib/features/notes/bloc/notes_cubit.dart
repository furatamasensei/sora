import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/load_status.dart';
import '../../../core/watch_changes.dart';
import '../../../l10n/app_localizations.dart';
import '../data/memo.dart';
import '../data/notes_repository.dart';

class NotesState extends Equatable {
  const NotesState({this.memos = const {}, this.status = LoadStatus.loading, this.stale = false, this.message, this.messageId = 0, this.folder, this.query = ''});
  final Memos memos;

  /// The folder being viewed; null at the top.
  final String? folder;

  /// What is searched for; empty when not searching.
  final String query;
  final LoadStatus status;
  final bool stale;
  final String? message;
  final int messageId;

  /// What the current folder holds; while searching, the notes in any folder with every word of [query] in their
  /// title or body.
  List<MapEntry<String, Memo>> get shown {
    final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return children(folder);
    return [
      for (final e in memos.entries)
        if (!e.value.folder && words.every('${e.value.title} ${e.value.body}'.toLowerCase().contains)) e,
    ]..sort((a, b) => _order(a.value, b.value));
  }

  /// The parent `m` shows under: its folder, or the top when that folder is gone (deleted on another device) or when
  /// `m` is a folder whose parents lead back to itself (two devices moved folders into each other), so nothing is
  /// out of reach.
  String? parentOf(Memo m) {
    final p = m.inFolder;
    if (memos[p]?.folder != true) return null;
    final seen = <String>{};
    for (String? id = p; id != null && memos[id]?.folder == true && seen.add(id); id = memos[id]!.inFolder) {
      if (identical(memos[memos[id]!.inFolder], m)) return null;
    }
    return p;
  }

  /// Folders first (starred ones, then by name), then pinned notes, then newest.
  List<MapEntry<String, Memo>> children(String? folder) => [
    for (final e in memos.entries)
      if (parentOf(e.value) == folder) e,
  ]..sort((a, b) => _order(a.value, b.value));

  static int _order(Memo a, Memo b) {
    if (a.folder != b.folder) return a.folder ? -1 : 1;
    if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
    if (a.folder) return a.title.toLowerCase().compareTo(b.title.toLowerCase());
    return b.updated.compareTo(a.updated);
  }

  /// The folders from the top down to `folder`.
  List<MapEntry<String, Memo>> path(String? folder) {
    final out = <MapEntry<String, Memo>>[];
    for (var id = folder; id != null && memos[id] != null && out.length < memos.length; id = parentOf(memos[id]!)) {
      out.insert(0, MapEntry(id, memos[id]!));
    }
    return out;
  }

  /// Whether `id` may go into `into`: not where it already is, and a folder not into itself or below itself.
  bool canMove(String id, String? into) {
    final m = memos[id];
    if (m == null || parentOf(m) == into) return false;
    return !path(into).any((e) => e.key == id);
  }

  NotesState copyWith({Memos? memos, LoadStatus? status, bool? stale, String? message, String? Function()? folder, String? query}) => NotesState(
    memos: memos ?? this.memos,
    status: status ?? this.status,
    stale: stale ?? this.stale,
    message: message,
    messageId: message == null ? messageId : messageId + 1,
    folder: folder == null ? this.folder : folder(),
    query: query ?? this.query,
  );

  @override
  List<Object?> get props => [memos, status, stale, message, messageId, folder, query];
}

/// The notes page: shows what is known at once, saves and deletes optimistically (rolled back when the save fails).
class NotesCubit extends Cubit<NotesState> {
  /// Starts from what the repository already knows (the prefetch), so the page's first frame has data: no loading.
  NotesCubit(this._repo, {DateTime Function()? clock, AppLocalizations? l10n})
    : _clock = clock ?? DateTime.now,
      _l10n = l10n ?? lookupAppLocalizations(const Locale('id')),
      super(_repo.snapshot == null ? const NotesState() : NotesState(memos: _repo.snapshot!, status: LoadStatus.ready)) {
    _changesSub = watchChanges(() => _repo.changes, _syncFromSnapshot);
  }
  final NotesRepository _repo;
  final DateTime Function() _clock;
  StreamSubscription<void>? _changesSub;

  /// The user's texts for the messages this page shows; Indonesian when not given (tests).
  final AppLocalizations _l10n;

  // The Indonesian text the default (id) catalogue gives, kept for the tests' plain cubits.
  static String get saveFailed => lookupAppLocalizations(const Locale('id')).notesSaveFailed;

  void _syncFromSnapshot() {
    if (isClosed) return;
    final snap = _repo.snapshot;
    if (snap == null) return;
    emit(state.copyWith(memos: snap, status: LoadStatus.ready, stale: false));
  }

  Future<void> load({bool force = false}) async {
    Memos? cached;
    if (!force && state.status != LoadStatus.ready) {
      cached = await _repo.cached();
      if (cached != null && !isClosed) emit(state.copyWith(memos: cached, status: LoadStatus.ready, stale: true));
    }
    final fresh = await (force ? _repo.fetch(force: true) : _repo.fetch());
    if (isClosed) return;
    if (fresh == null) {
      final hasData = cached != null || state.status == LoadStatus.ready;
      emit(state.copyWith(status: hasData ? LoadStatus.ready : LoadStatus.failed, stale: hasData));
    } else {
      emit(state.copyWith(memos: fresh.memos, status: LoadStatus.ready, stale: fresh.stale));
    }
  }

  @override
  Future<void> close() {
    _changesSub?.cancel();
    return super.close();
  }

  /// A new note's id, unique across devices: the time in milliseconds.
  String newId() => 'n${_clock().millisecondsSinceEpoch}';

  /// Saves `memo` under `id` when it changed (an empty new note is dropped).
  Future<void> save(String id, Memo memo) async {
    final old = state.memos[id];
    if (old == null && memo.isEmpty) return;
    if (old != null && old == memo.copyWith(updated: old.updated)) return;
    final stamped = memo.copyWith(updated: _clock().millisecondsSinceEpoch ~/ 1000);
    await _apply({...state.memos, id: stamped}, () => _repo.save(id, stamped));
  }

  Future<void> delete(String id) async => _apply({...state.memos}..remove(id), () => _repo.save(id, null));

  void open(String? folder) => emit(state.copyWith(folder: () => folder));

  void search(String q) => emit(state.copyWith(query: q));

  /// A new folder in the current one holding `members`; its id.
  Future<String> createFolder(String name, List<String> members) async {
    final id = newId();
    final folder = Memo(title: name, folder: true, inFolder: state.folder, updated: _clock().millisecondsSinceEpoch ~/ 1000);
    await _change({id: folder, for (final m in members) if (state.memos[m] != null) m: state.memos[m]!.copyWith(inFolder: () => id)});
    return id;
  }

  /// Renaming and moving are not edits: `updated` (the order) stays.
  Future<void> rename(String id, String name) async {
    final m = state.memos[id];
    if (m != null && m.title != name) await _change({id: m.copyWith(title: name)});
  }

  /// A folder's colour (`#RRGGBB`), or null for the default look.
  Future<void> setColor(String id, String? color) async {
    final m = state.memos[id];
    if (m != null && m.color != color) await _change({id: m.copyWith(color: () => color)});
  }

  /// A starred folder comes first (`pinned`, like a pinned note).
  Future<void> star(String id, bool on) async {
    final m = state.memos[id];
    if (m != null && m.pinned != on) await _change({id: m.copyWith(pinned: on)});
  }

  Future<void> move(List<String> ids, String? into) async {
    final ok = [for (final id in ids) if (state.canMove(id, into)) id];
    if (ok.isNotEmpty) await _change({for (final id in ok) id: state.memos[id]!.copyWith(inFolder: () => into)});
  }

  /// Its contents go to its parent, so no note is lost.
  Future<void> deleteFolder(String id) async {
    final f = state.memos[id];
    if (f == null) return;
    final up = state.parentOf(f);
    await _change({id: null, for (final e in state.children(id)) e.key: e.value.copyWith(inFolder: () => up)});
  }

  Future<void> _change(Map<String, Memo?> changes) {
    final local = {...state.memos};
    changes.forEach((k, v) => v == null ? local.remove(k) : local[k] = v);
    return _apply(local, () => _repo.saveAll(changes));
  }

  Future<void> _apply(Memos local, Future<bool> Function() save) async {
    final before = state.memos;
    emit(state.copyWith(memos: local));
    if (!await save() && !isClosed) emit(state.copyWith(memos: before, message: _l10n.notesSaveFailed));
  }
}
