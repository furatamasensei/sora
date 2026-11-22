// The account's free-text notes on the Sorarin server (`/memos`; Sora's `catatan` writes the same). Reads come from
// memory (prefetched at sign-in), then the disk cache, then the network; each note is saved on its own.
import 'dart:typed_data';

import '../../../core/network/api_client.dart';
import 'memo.dart';

class NotesRepository {
  NotesRepository(this._api);
  final ApiClient _api;
  Memos? _memory;

  /// The notes known in memory, for a page's first frame; null before anything is known.
  Memos? get snapshot => _memory == null ? null : {..._memory!};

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

  /// Warms memory so the page opens with data and no loading: the disk cache at once (offline too), then the network.
  Future<void> prefetch() async {
    if (_memory == null) {
      final r = await _api.get('/memos', cachedOnly: true);
      if (r.ok) _memory ??= _parse(r.data);
    }
    await fetch();
  }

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

  /// Stores an image for a note (`/attachments`, sealed per account); its id, or null when refused or offline.
  Future<String?> uploadImage(String name, String mime, List<int> bytes) async {
    final r = await _api.upload('/attachments', bytes, mime: mime, name: name);
    final id = r.data is Map ? (r.data as Map)['id'] : null;
    return r.ok && id is String ? id : null;
  }

  /// An image's bytes by its src (`att:<id>`, fetched once per app run: files never change under an id; a failed fetch
  /// is tried again), or `local:<key>`, an upload still going from this phone.
  Future<Uint8List?> image(String src) =>
      _images[src] ??
      (src.startsWith('att:')
          ? _images[src] = _api.download('/attachments/${src.substring(4)}').then((r) {
              if (r.$2 == null) _images.remove(src);
              return r.$2;
            })
          : Future.value());

  /// Keeps an image's bytes under `src`: one just picked (shown before its upload ends), then under its `att:` id.
  void remember(String src, Uint8List bytes) => _images[src] = Future.value(bytes);

  final _images = <String, Future<Uint8List?>>{};
}
