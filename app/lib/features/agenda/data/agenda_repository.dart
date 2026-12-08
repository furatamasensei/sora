// The account's built-in Agenda events on the Sorarin server (`/agenda`; Sora's `kalender` writes the same).
// Reads come from memory (prefetched at sign-in), then the disk cache, then the network; 0 Google API calls.
import 'dart:async';

import '../../../core/network/api_client.dart';
import 'agenda_event.dart';

typedef AgendaEvents = Map<String, AgendaEvent>;

enum AgendaSyncStatus { ok, notConnected, failed }

class AgendaSyncResult {
  const AgendaSyncResult(this.status, {this.events, this.notesUpdated = false, this.syncedAt});

  final AgendaSyncStatus status;
  final AgendaEvents? events;
  final bool notesUpdated;
  final int? syncedAt;
}

class AgendaRepository {
  AgendaRepository(this._api);

  final ApiClient _api;
  AgendaEvents? _memory;
  int? _lastSync;
  final _changes = StreamController<void>.broadcast();

  /// Emits when Sora updates calendar or to-do items in the background.
  Stream<void> get changes => _changes.stream;

  /// Latest completed Google Calendar sync timestamp (Unix seconds), if known this session.
  int? get lastSync => _lastSync;

  /// The events known in memory, for a page's first frame; null before anything is known.
  AgendaEvents? get snapshot => _memory == null ? null : {..._memory!};

  /// What is known now without waiting: memory, else the disk cache; null when neither has anything.
  Future<AgendaEvents?> cached() async {
    if (_memory != null) return {..._memory!};
    final r = await _api.get('/agenda', cachedOnly: true);
    return r.ok ? _parse(r.data) : null;
  }

  /// The server's events (the cached copy when offline); null when there is nothing at all.
  Future<({AgendaEvents events, bool stale})?> fetch({bool force = false}) async {
    final r = await _api.get('/agenda', force: force);
    if (!r.ok) return null;
    if ((r.fromMemory || r.unchanged) && _memory != null) return (events: {..._memory!}, stale: false);
    final events = _parse(r.data);
    if (!r.fromCache) {
      _memory = events;
      _changes.add(null);
    }
    return (events: {...events}, stale: r.fromCache);
  }

  /// Warms memory so the page opens with data and no loading: the disk cache at once (offline too), then the network.
  Future<void> prefetch() async {
    if (_memory == null) {
      final r = await _api.get('/agenda', cachedOnly: true);
      if (r.ok) _memory ??= _parse(r.data);
    }
    await fetch();
  }

  /// Saves one Agenda event (`PUT /agenda`). Returns the server's synced copy (with `gcal_id`/`gcal_hash`), or null on failure.
  Future<AgendaEvent?> save(String id, AgendaEvent event) async {
    final r = await _api.send('PUT', '/agenda', body: {id: event.toJson()});
    if (!r.ok) return null;
    if (r.data is Map && (r.data as Map).containsKey(id)) {
      final parsed = _parse(r.data);
      _memory = parsed;
      _changes.add(null);
      return parsed[id] ?? event;
    }
    _memory = {...?_memory, id: event};
    _changes.add(null);
    return event;
  }

  /// Deletes an Agenda event (`PUT /agenda` with `{id: null}`); false when it did not reach the server.
  Future<bool> delete(String id) async {
    final r = await _api.send('PUT', '/agenda', body: {id: null});
    if (!r.ok) return false;
    if (r.data is Map) {
      final parsed = _parse(r.data);
      _memory = parsed..remove(id);
    } else {
      _memory = {...?_memory}..remove(id);
    }
    _changes.add(null);
    return true;
  }

  /// Runs an explicit 2-way incremental sync with Google Calendar (`POST /agenda/sync`).
  Future<AgendaSyncResult> syncGoogle() async {
    // the server allows this route 2 minutes (it waits on Google), longer than any other route's 30 s
    final r = await _api.send('POST', '/agenda/sync', receiveTimeout: const Duration(minutes: 2));
    if (r.status == 409) return const AgendaSyncResult(AgendaSyncStatus.notConnected);
    if (!r.ok) return const AgendaSyncResult(AgendaSyncStatus.failed);
    if (r.data is Map) {
      final m = r.data as Map;
      final events = m['events'] is Map ? _parse(m['events']) : (_memory != null ? {..._memory!} : <String, AgendaEvent>{});
      _memory = events;
      final syncedAt = (m['synced_at'] as num?)?.toInt();
      if (syncedAt != null) _lastSync = syncedAt;
      if (m['notes_updated'] == true) _api.invalidate('/notes');
      _changes.add(null);
      return AgendaSyncResult(
        AgendaSyncStatus.ok,
        events: events,
        notesUpdated: m['notes_updated'] == true,
        syncedAt: syncedAt,
      );
    }
    _changes.add(null);
    return AgendaSyncResult(AgendaSyncStatus.ok, events: snapshot);
  }

  void forget() {
    _memory = null;
    _lastSync = null;
  }

  /// Refreshes Agenda state when Sora invokes or completes `kalender` or `daftar` tools.
  StreamSubscription<void> followSora(Stream<({String kind, String text})> events) => events
      .where(
        (e) =>
            ((e.kind == 'tool_call' || e.kind == 'tool_result') &&
                (e.text.contains('kalender') || e.text.contains('daftar'))) ||
            (e.kind == 'changed' &&
                (e.text == 'agenda' || e.text == 'kalender' || e.text == 'daftar' || e.text == 'todo')),
      )
      .asyncMap((_) async {
        final r = await fetch(force: true);
        if (r == null) _changes.add(null);
      })
      .listen(null);

  static AgendaEvents _parse(Object? data) {
    if (data is! Map) return {};
    return {
      for (final e in data.entries)
        if ('${e.key}' != '_sync' && e.value is Map) '${e.key}': AgendaEvent.fromJson('${e.key}', e.value),
    };
  }
}
