// What Sora knows about the owner and how she should behave: the facts (`/memories`), and the two custom
// instructions plus the "boleh mengingat" switch (the account's `/settings`, read through `/prefs` so every
// get them too). Reads come from memory (prefetched at sign-in), then the disk cache, then the network.
import 'dart:async';

import '../../../core/network/api_client.dart';
import 'memory_fact.dart';

/// The owner's instructions and switch; defaults match a fresh account (remembering on, nothing written).
class MemoryPrefs {
  const MemoryPrefs({this.about = '', this.style = '', this.remember = true});
  final String about;
  final String style;
  final bool remember;
}

class MemoryRepository {
  MemoryRepository(this._api);
  final ApiClient _api;
  List<MemoryFact>? _facts;
  MemoryPrefs? _prefs;
  final _changes = StreamController<void>.broadcast();

  /// Emits whenever memories or preferences update from a fetch, local write, or Sora event.
  Stream<void> get changes => _changes.stream;

  /// The facts known in memory, newest first, for a page's first frame; null before anything is known.
  List<MemoryFact>? get snapshot => _facts == null ? null : ([..._facts!]..sort((a, b) => b.created.compareTo(a.created)));

  /// The instructions and switch known in memory; null before anything is known.
  MemoryPrefs? get prefs => _prefs;

  /// Warms memory so the pages open with data and no loading: the disk cache at once, then the network.
  Future<void> prefetch() async {
    if (_facts == null) {
      final r = await _api.get('/prefs', cachedOnly: true);
      if (r.ok) _read(r.data);
    }
    await fetch();
  }

  Future<bool> fetch({bool force = false}) async {
    final r = await _api.get('/prefs', force: force);
    if (!r.ok) return false;
    if ((r.fromMemory || r.unchanged) && _facts != null) return true;
    _read(r.data);
    if (!r.fromCache) _changes.add(null);
    return true;
  }

  void _read(Object? data) {
    if (data is! Map) return;
    final facts = data['facts'];
    _facts = facts is Map ? [for (final e in facts.entries) MemoryFact.fromJson('${e.key}', e.value)] : [];
    _prefs = MemoryPrefs(
      about: '${data['about'] ?? ''}',
      style: '${data['style'] ?? ''}',
      remember: data['remember'] is bool ? data['remember'] as bool : true,
    );
  }

  /// Saves the instructions and/or the switch; only what is given is sent (the server merges per key).
  Future<bool> savePrefs({bool? remember, String? about, String? style}) async {
    if (remember == null && about == null && style == null) return true;
    final ok = (await _api.send('PUT', '/settings', body: {'remember': ?remember, 'about': ?about, 'style': ?style})).ok;
    if (ok) {
      _api.invalidate('/prefs');
      _prefs = MemoryPrefs(about: about ?? _prefs?.about ?? '', style: style ?? _prefs?.style ?? '', remember: remember ?? _prefs?.remember ?? true);
      _changes.add(null);
    }
    return ok;
  }

  /// Saves one fact; null forgets it.
  Future<bool> save(String id, MemoryFact? fact) async {
    final ok = (await _api.send('PUT', '/memories', body: {id: fact?.toJson()})).ok;
    if (ok) {
      _api.invalidate('/prefs');
      if (_facts != null) {
        final facts = {for (final f in _facts!) f.id: f};
        fact == null ? facts.remove(id) : facts[id] = fact;
        _facts = facts.values.toList();
      }
      _changes.add(null);
    }
    return ok;
  }

  /// Forgets every fact in one request.
  Future<bool> forgetAll() async {
    final ids = {for (final f in _facts ?? const <MemoryFact>[]) f.id};
    if (ids.isEmpty) return true;
    final ok = (await _api.send('PUT', '/memories', body: {for (final id in ids) id: null})).ok;
    if (ok) {
      _api.invalidate('/prefs');
      _facts = [];
      _changes.add(null);
    }
    return ok;
  }

  void forget() {
    _facts = null;
    _prefs = null;
  }

  /// Refreshes memory facts when Sora remembers something during chat.
  StreamSubscription<void> followSora(Stream<({String kind, String text})> events) => events
      .where((e) => e.kind == 'memory' || (e.kind == 'changed' && e.text == 'memory'))
      .listen((_) => unawaited(fetch(force: true)));
}
