import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/load_status.dart';
import '../data/memo.dart';
import '../data/notes_repository.dart';

class NotesState extends Equatable {
  const NotesState({this.memos = const {}, this.status = LoadStatus.loading, this.stale = false, this.query = '', this.message, this.messageId = 0});
  final Memos memos;
  final LoadStatus status;
  final bool stale;
  final String query;
  final String? message;
  final int messageId;

  /// Matching notes: pinned first, then newest; every query word must be in the title or body.
  List<MapEntry<String, Memo>> get shown {
    final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    return memos.entries.where((e) => words.every('${e.value.title} ${e.value.body}'.toLowerCase().contains)).toList()
      ..sort((a, b) => a.value.pinned != b.value.pinned ? (a.value.pinned ? -1 : 1) : b.value.updated.compareTo(a.value.updated));
  }

  NotesState copyWith({Memos? memos, LoadStatus? status, bool? stale, String? query, String? message}) => NotesState(
    memos: memos ?? this.memos,
    status: status ?? this.status,
    stale: stale ?? this.stale,
    query: query ?? this.query,
    message: message,
    messageId: message == null ? messageId : messageId + 1,
  );

  @override
  List<Object?> get props => [memos, status, stale, query, message, messageId];
}

/// The notes page: shows what is known at once, saves and deletes optimistically (rolled back when the save fails).
class NotesCubit extends Cubit<NotesState> {
  /// Starts from what the repository already knows (the prefetch), so the page's first frame has data: no loading.
  NotesCubit(this._repo, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now,
      super(_repo.snapshot == null ? const NotesState() : NotesState(memos: _repo.snapshot!, status: LoadStatus.ready));
  final NotesRepository _repo;
  final DateTime Function() _clock;

  static const saveFailed = 'Gagal menyimpan catatan ke server';

  Future<void> load() async {
    final cached = await _repo.cached();
    if (cached != null && !isClosed) emit(state.copyWith(memos: cached, status: LoadStatus.ready, stale: true));
    final fresh = await _repo.fetch();
    if (isClosed) return;
    if (fresh == null) {
      emit(state.copyWith(status: cached == null ? LoadStatus.failed : LoadStatus.ready, stale: cached != null));
    } else {
      emit(state.copyWith(memos: fresh.memos, status: LoadStatus.ready, stale: fresh.stale));
    }
  }

  void search(String q) => emit(state.copyWith(query: q));

  /// A new note's id, unique across devices: the time in milliseconds.
  String newId() => 'n${_clock().millisecondsSinceEpoch}';

  /// Saves `memo` under `id` when it changed (an empty new note is dropped).
  Future<void> save(String id, Memo memo) async {
    final old = state.memos[id];
    if (old == null && memo.isEmpty) return;
    if (old != null && old.title == memo.title && old.body == memo.body && old.pinned == memo.pinned) return;
    final stamped = memo.copyWith(updated: _clock().millisecondsSinceEpoch ~/ 1000);
    await _apply({...state.memos, id: stamped}, () => _repo.save(id, stamped));
  }

  Future<void> delete(String id) async => _apply({...state.memos}..remove(id), () => _repo.save(id, null));

  Future<void> _apply(Memos local, Future<bool> Function() save) async {
    final before = state.memos;
    emit(state.copyWith(memos: local));
    if (!await save() && !isClosed) emit(state.copyWith(memos: before, message: saveFailed));
  }
}
