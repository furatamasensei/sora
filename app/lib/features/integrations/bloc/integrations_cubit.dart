// The Integrasi page and a tool's page share this: the installed state comes from the server, and every action
// reloads it, so uninstalling on one device shows everywhere.
import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/load_status.dart';
import '../../../core/network/api_client.dart';
import '../../../core/watch_changes.dart';
import '../data/integrations_repository.dart';

class IntegrationsState extends Equatable {
  const IntegrationsState({this.status = LoadStatus.loading, this.tools = const [], this.busy});

  final LoadStatus status;
  final List<IntegrationTool> tools;

  /// The tool whose install/uninstall is running.
  final String? busy;

  IntegrationTool? tool(String id) {
    for (final t in tools) {
      if (t.id == id) return t;
    }
    return null;
  }

  IntegrationsState copyWith({LoadStatus? status, List<IntegrationTool>? tools, String? busy, bool clearBusy = false}) =>
      IntegrationsState(status: status ?? this.status, tools: tools ?? this.tools, busy: clearBusy ? null : busy ?? this.busy);

  @override
  List<Object?> get props => [status, tools, busy];
}

class IntegrationsCubit extends Cubit<IntegrationsState> {
  /// Starts from what the repository already knows (the prefetch), so the page's first frame has the tools.
  IntegrationsCubit(this._repo)
    : super(_repo.snapshot == null ? const IntegrationsState() : IntegrationsState(status: LoadStatus.ready, tools: _repo.snapshot!)) {
    _changesSub = watchChanges(() => _repo.changes, _syncFromSnapshot);
  }

  final IntegrationsRepository _repo;
  StreamSubscription<void>? _changesSub;

  void _syncFromSnapshot() {
    if (isClosed) return;
    final tools = _repo.snapshot;
    if (tools != null) emit(state.copyWith(status: LoadStatus.ready, tools: tools));
  }

  Future<void> load({bool force = false}) async {
    final tools = await (force ? _repo.load(force: true) : _repo.load());
    if (isClosed) return;
    if (tools == null) {
      if (state.tools.isEmpty) emit(state.copyWith(status: LoadStatus.failed));
      return;
    }
    emit(state.copyWith(status: LoadStatus.ready, tools: tools));
  }

  @override
  Future<void> close() {
    _changesSub?.cancel();
    return super.close();
  }

  Future<ApiResponse?> install(String id) async {
    emit(state.copyWith(busy: id));
    ApiResponse? r;
    try {
      r = await _repo.install(id);
    } catch (_) {
      r = const ApiResponse(400, null); // Google failed (not a cancel): the page shows the generic request error
    } finally {
      if (!isClosed) emit(state.copyWith(clearBusy: true));
    }
    if (r != null && r.ok) {
      // Google said yes and the server stored it: installed now, the reload only fills in the account
      if (!isClosed) {
        emit(state.copyWith(tools: [for (final t in state.tools) t.id == id ? IntegrationTool(id: id, installed: true) : t]));
      }
      await load();
    }
    return r;
  }

  /// Optimistic: the tool shows uninstalled at once, and comes back if the server refuses.
  Future<ApiResponse> uninstall(String id) async {
    final before = state.tools;
    emit(
      state.copyWith(
        busy: id,
        tools: [for (final t in before) t.id == id ? IntegrationTool(id: t.id, installed: false) : t],
      ),
    );
    final r = await _repo.uninstall(id);
    if (!isClosed) emit(state.copyWith(clearBusy: true, tools: r.ok ? null : before));
    if (r.ok) await load();
    return r;
  }

  Future<int> localOnly() => _repo.localOnly();

  Future<(String?, ApiResponse)> pickerUrl() => _repo.pickerUrl();

  Future<(int, int)?> syncAgenda() => _repo.syncAgenda();
}
