// The account's free-text notes on the Sorarin server (`/memos`; Sora's `catatan` writes the same). Reads come from
// memory (prefetched at sign-in), then the disk cache, then the network; each note is saved on its own.
import '../../../core/network/api_client.dart';
import 'memo.dart';

class NotesRepository {
  NotesRepository(this._api);
  final ApiClient _api;
  Memos? _memory;

  Future<Memos?> cached() async {
    if (_memory != null) return {..._memory!};
    final r = await _api.get('/memos', cachedOnly: true);
    return r.ok ? _parse(r.data) : null;
  }

  Future<({Memos memos, bool stale})?> fetch() async {
    final r = await _api.get('/memos');
    if (!r.ok) return null;
    final m = _parse(r.data);
    if (!r.fromCache) _memory = m;
    return (memos: {...m}, stale: r.fromCache);
  }

  Future<void> prefetch() async => fetch();

  /// Saves one note; null deletes it.
  Future<bool> save(String id, Memo? memo) async {
    final ok = (await _api.send('PUT', '/memos', body: {id: memo?.toJson()})).ok;
    if (ok) {
      final m = {...?_memory};
      memo == null ? m.remove(id) : m[id] = memo;
      _memory = m;
    }
    return ok;
  }

  void forget() => _memory = null;

  static Memos _parse(Object? data) => data is Map ? {for (final e in data.entries) '${e.key}': Memo.fromJson(e.value)} : {};
}
