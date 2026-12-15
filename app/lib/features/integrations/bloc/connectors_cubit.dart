// The connectors page and a connector's page share this: the list comes from the server, every action reloads it, and
// a connect opens the browser then polls the list (the OAuth callback lands in the browser, not in the app).
import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/watch_changes.dart';
import '../data/connectors_repository.dart';

/// Opens the server's authorize page the way every other outbound link goes: outside the app.
Future<bool> defaultOpen(Uri url) => launchUrl(url, mode: LaunchMode.externalApplication);

class ConnectorsState extends Equatable {
  const ConnectorsState({this.loading = true, this.items = const [], this.pendingId, this.error});

  final bool loading;
  final List<Connector> items;

  /// The connector whose connect is running (opening the browser, then waiting for the callback).
  final String? pendingId;

  /// The contract code of the last failed action, for the page to say plainly; null when nothing failed.
  final String? error;

  Connector? item(String id) {
    for (final c in items) {
      if (c.id == id) return c;
    }
    return null;
  }

  ConnectorsState copyWith({
    bool? loading,
    List<Connector>? items,
    String? pendingId,
    bool clearPending = false,
    String? error,
    bool clearError = false,
  }) => ConnectorsState(
    loading: loading ?? this.loading,
    items: items ?? this.items,
    pendingId: clearPending ? null : pendingId ?? this.pendingId,
    error: clearError ? null : error ?? this.error,
  );

  @override
  List<Object?> get props => [loading, items, pendingId, error];
}

class ConnectorsCubit extends Cubit<ConnectorsState> {
  ConnectorsCubit(
    this._source, {
    this.open = defaultOpen,
    this.pollEvery = const Duration(seconds: 2),
    this.pollFor = const Duration(minutes: 2),
    List<Connector>? initial,
  }) : super(initial == null ? const ConnectorsState() : ConnectorsState(loading: false, items: initial)) {
    final src = _source;
    if (src is ConnectorsRepository) {
      _changesSub = watchChanges(() => src.changes, () {
        final items = src.snapshot;
        if (!isClosed && items != null) emit(state.copyWith(loading: false, items: items));
      });
    }
  }

  final ConnectorsSource _source;
  StreamSubscription<void>? _changesSub;
  bool _awaitingBrowser = false;

  // Completed when the app comes back while a connect is waiting, so its poll checks once and stops.
  Completer<void>? _returned;

  /// The browser; false when it did not open.
  final Future<bool> Function(Uri) open;

  /// How often a pending connect asks the list again, and for how long: the callback is answered in the browser.
  final Duration pollEvery;
  final Duration pollFor;

  /// Refreshes the list; what is already shown stays meanwhile (only an empty page shows the spinner).
  Future<void> load({bool force = false}) async {
    final nextLoading = state.items.isEmpty;
    if (state.loading != nextLoading || state.error != null) {
      emit(state.copyWith(loading: nextLoading, clearError: true));
    }
    try {
      final src = _source;
      final items = force && src is ConnectorsRepository ? await src.list(force: true) : await _source.list();
      if (!isClosed) emit(ConnectorsState(loading: false, items: items));
    } on ConnectorsException catch (e) {
      if (!isClosed) emit(state.copyWith(loading: false, error: e.code));
    }
  }

  @override
  Future<void> close() {
    _changesSub?.cancel();
    return super.close();
  }

  /// Connects [id]: opens the OAuth page and waits for the server to report it connected.
  /// Connects [id] (the browser sign-in when it asks for one); the refusal code, or null.
  Future<String?> connect(String id) => _connect(id);

  /// Adds the owner's own server and starts connecting it, so the sheet can close; the add's refusal code, or null.
  Future<String?> addCustom(String url, {String? name}) async {
    emit(state.copyWith(clearError: true));
    try {
      final added = await _source.addCustom(url, name: name);
      await load();
      unawaited(_connect(added.id));
      return null;
    } on ConnectorsException catch (e) {
      if (!isClosed) emit(state.copyWith(error: e.code));
      return e.code;
    }
  }

  /// Optimistic: the card shows it disconnected (an own server gone) at once, and comes back if the server refuses.
  Future<void> disconnect(String id) async {
    final before = state.items;
    emit(
      state.copyWith(
        clearError: true,
        items: [
          for (final c in before)
            if (c.id != id)
              c
            else if (!c.custom)
              Connector(
                id: c.id,
                name: c.name,
                group: c.group,
                icon: c.icon,
                custom: c.custom,
                url: c.url,
                state: ConnectorState.available,
                tools: c.tools,
              ),
        ],
      ),
    );
    try {
      await _source.disconnect(id);
      await load();
    } on ConnectorsException catch (e) {
      if (!isClosed) emit(state.copyWith(items: before, error: e.code));
    }
  }

  /// Back from the browser: the callback may have connected it meanwhile. A pending connect stops its poll and checks
  /// the list once, so cancelling the sign-in clears its spinner at once.
  /// Only bypasses the freshness TTL when an OAuth browser flow was actually opened.
  void resumed() {
    if (state.pendingId != null) {
      final returned = _returned;
      if (returned != null && !returned.isCompleted) returned.complete();
      return;
    }
    final force = _awaitingBrowser;
    _awaitingBrowser = false;
    unawaited(load(force: force));
  }

  Future<String?> _connect(String id) async {
    emit(state.copyWith(pendingId: id, clearError: true));
    try {
      final result = await _source.connect(id);
      if (result is ConnectAuthorize) {
        var opened = false;
        try {
          opened = await open(Uri.parse(result.url));
        } catch (_) {
          // no browser: same as a screen that did not open
        }
        if (!opened) {
          if (!isClosed) emit(state.copyWith(clearPending: true));
          return null;
        }
        _awaitingBrowser = true;
        await _waitConnected(id);
      } else {
        await load();
      }
      return null;
    } on ConnectorsException catch (e) {
      if (!isClosed) emit(state.copyWith(clearPending: true, error: e.code));
      return e.code;
    }
  }

  /// Asks the list until [id] is connected (the server stored the connection) or gone, or [pollFor] runs out.
  /// A connector that was [ConnectorState.reconnect] also stops only on connected: the owner still has to sign in.
  Future<void> _waitConnected(String id) async {
    final deadline = DateTime.now().add(pollFor);
    final returned = _returned = Completer<void>();
    try {
      while (!isClosed && DateTime.now().isBefore(deadline)) {
        await returned.future.timeout(pollEvery, onTimeout: () {});
        if (isClosed) return;
        try {
          final src = _source;
          final items = src is ConnectorsRepository ? await src.list(force: true) : await _source.list();
          if (isClosed) return;
          emit(state.copyWith(items: items));
          final c = state.item(id);
          if (c == null || c.state == ConnectorState.connected) {
            _awaitingBrowser = false;
            break;
          }
          if (returned.isCompleted) {
            _awaitingBrowser = false;
            break;
          }
        } on ConnectorsException {
          // offline while waiting: keep asking until the deadline
          if (returned.isCompleted) break;
        }
      }
    } finally {
      if (identical(_returned, returned)) _returned = null;
      if (!isClosed) emit(state.copyWith(clearPending: true));
    }
  }
}
