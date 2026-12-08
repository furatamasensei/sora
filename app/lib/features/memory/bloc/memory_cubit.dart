import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/load_status.dart';
import '../../../core/watch_changes.dart';
import '../../../l10n/app_localizations.dart';
import '../data/memory_fact.dart';
import '../data/memory_repository.dart';

class MemoryState extends Equatable {
  const MemoryState({this.facts = const [], this.status = LoadStatus.loading, this.message, this.messageId = 0});
  final List<MemoryFact> facts;
  final LoadStatus status;
  final String? message;
  final int messageId;

  MemoryState copyWith({List<MemoryFact>? facts, LoadStatus? status, String? message}) => MemoryState(
    facts: facts ?? this.facts,
    status: status ?? this.status,
    message: message,
    messageId: message == null ? messageId : messageId + 1,
  );

  @override
  List<Object?> get props => [facts, status, message, messageId];
}

/// The remembered facts: shows what the repository already knows at once, deletes optimistically (rolled back when
/// the save fails).
class MemoryCubit extends Cubit<MemoryState> {
  MemoryCubit(this._repo, {AppLocalizations? l10n})
    : _l10n = l10n ?? lookupAppLocalizations(const Locale('id')),
      super(_repo.snapshot == null ? const MemoryState() : MemoryState(facts: _repo.snapshot!, status: LoadStatus.ready)) {
    _changesSub = watchChanges(() => _repo.changes, _syncFromSnapshot);
  }
  final MemoryRepository _repo;
  StreamSubscription<void>? _changesSub;

  /// The user's texts for the messages this page shows; Indonesian when not given (tests).
  final AppLocalizations _l10n;

  void _syncFromSnapshot() {
    if (isClosed) return;
    final facts = _repo.snapshot;
    if (facts != null) emit(state.copyWith(facts: facts, status: LoadStatus.ready));
  }

  Future<void> load({bool force = false}) async {
    final fresh = await (force ? _repo.fetch(force: true) : _repo.fetch());
    if (isClosed) return;
    final facts = _repo.snapshot;
    emit(state.copyWith(
      facts: facts ?? state.facts,
      status: fresh || facts != null ? LoadStatus.ready : LoadStatus.failed,
    ));
  }

  @override
  Future<void> close() {
    _changesSub?.cancel();
    return super.close();
  }

  Future<void> delete(MemoryFact fact) => _apply([...state.facts.where((f) => f.id != fact.id)], () => _repo.save(fact.id, null));

  Future<void> deleteAll() => _apply(const [], _repo.forgetAll);

  Future<void> _apply(List<MemoryFact> local, Future<bool> Function() save) async {
    if (local.isEmpty && state.facts.isEmpty) return;
    final before = state.facts;
    emit(state.copyWith(facts: local));
    if (!await save() && !isClosed) emit(state.copyWith(facts: before, message: _l10n.memorySaveFailed));
  }
}
