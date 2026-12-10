// The Otomasi page: rows come from the server, and every write reloads them, so a change made on another device shows.
import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/load_status.dart';
import '../../../core/network/api_client.dart';
import '../../../core/watch_changes.dart';
import '../data/automations_repository.dart';

class AutomationsState {
  const AutomationsState({this.status = LoadStatus.loading, this.items = const [], this.busy});

  final LoadStatus status;
  final List<Automation> items;

  /// The id whose switch, run or delete is in flight.
  final String? busy;

  AutomationsState copyWith({LoadStatus? status, List<Automation>? items, String? busy, bool clearBusy = false}) =>
      AutomationsState(status: status ?? this.status, items: items ?? this.items, busy: clearBusy ? null : busy ?? this.busy);
}

class AutomationsCubit extends Cubit<AutomationsState> {
  /// Starts from what the repository already knows (the prefetch), so the page's first frame has the rows.
  AutomationsCubit(this._repo)
    : super(_repo.snapshot == null ? const AutomationsState() : AutomationsState(status: LoadStatus.ready, items: _repo.snapshot!)) {
    _changesSub = watchChanges(() => _repo.changes, _syncFromSnapshot);
  }

  final AutomationsRepository _repo;
  StreamSubscription<void>? _changesSub;

  void _syncFromSnapshot() {
    if (isClosed) return;
    final items = _repo.snapshot;
    if (items != null) emit(state.copyWith(status: LoadStatus.ready, items: items));
  }

  Future<void> load({bool force = false}) async {
    final items = await (force ? _repo.load(force: true) : _repo.load());
    if (isClosed) return;
    if (items == null) {
      if (state.items.isEmpty) emit(state.copyWith(status: LoadStatus.failed));
      return;
    }
    emit(state.copyWith(status: LoadStatus.ready, items: items));
  }

  @override
  Future<void> close() {
    _changesSub?.cancel();
    return super.close();
  }

  /// Creates (id null) or replaces one; the list reloads when the server took it.
  Future<ApiResponse> save({
    String? id,
    required String name,
    required String prompt,
    required AutomationSchedule schedule,
    required bool enabled,
  }) async {
    emit(state.copyWith(busy: id ?? 'new'));
    final r = id == null
        ? await _repo.create(name: name, prompt: prompt, schedule: schedule, enabled: enabled)
        : await _repo.update(id, name: name, prompt: prompt, schedule: schedule, enabled: enabled);
    if (!isClosed) emit(state.copyWith(clearBusy: true));
    if (r.ok) await load();
    return r;
  }

  /// The switch moves at once; it goes back, and the page says why, when the server refuses.
  Future<ApiResponse> setEnabled(Automation a, bool on) async {
    final before = state.items;
    emit(state.copyWith(items: [for (final x in before) x.id == a.id ? a.withEnabled(on) : x]));
    final r = await _repo.update(
      a.id,
      name: a.name,
      prompt: a.prompt,
      schedule: a.schedule,
      enabled: on,
    );
    if (isClosed) return r;
    // the server's copy carries the new next run
    if (r.ok) {
      await load();
    } else {
      emit(state.copyWith(items: before));
    }
    return r;
  }

  Future<ApiResponse> runNow(String id) async {
    emit(state.copyWith(busy: id));
    final r = await _repo.runNow(id);
    if (!isClosed) emit(state.copyWith(clearBusy: true));
    return r;
  }

  /// The row leaves at once and comes back when the server refuses.
  Future<ApiResponse> delete(String id) async {
    final before = state.items;
    emit(state.copyWith(items: [for (final x in before) if (x.id != id) x]));
    final r = await _repo.delete(id);
    if (isClosed) return r;
    if (r.ok) {
      await load();
    } else {
      emit(state.copyWith(items: before));
    }
    return r;
  }
}
