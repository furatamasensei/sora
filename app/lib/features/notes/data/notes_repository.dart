// The account's free-text notes on the Sorarin server (`/memos`; Sora's `catatan` writes the same). Reads come from
// memory (prefetched at sign-in), then the disk cache, then the network; each note is saved on its own.
import 'dart:async';
import 'dart:typed_data';

import '../../../core/network/api_client.dart';
import 'memo.dart';
import 'note_images.dart';
import 'note_markdown.dart';

class NotesRepository {
  NotesRepository(this._api, {NoteImages? images, Duration Function(int attempt)? retryAfter})
    : _pending = images ?? createNoteImages(),
      _retryAfter = retryAfter ?? ((n) => Duration(seconds: (2 << n.clamp(0, 5)))); // 2 s doubling, at most ~1 min
  final ApiClient _api;
  final NoteImages _pending;
  final Duration Function(int attempt) _retryAfter;
  Memos? _memory;
  final _changes = StreamController<void>.broadcast();

  /// Emits whenever notes change from a fetch, local save, or Sora event.
  Stream<void> get changes => _changes.stream;

  /// The notes known in memory, for a page's first frame; null before anything is known.
  Memos? get snapshot => _memory == null ? null : {..._memory!};

  Future<Memos?> cached() async {
    if (_memory != null) return {..._memory!};
    final r = await _api.get('/memos', cachedOnly: true);
    return r.ok ? _parse(r.data) : null;
  }

  Future<({Memos memos, bool stale})?> fetch({bool force = false}) async {
    final r = await _api.get('/memos', force: force);
    if (!r.ok) return null;
    if ((r.fromMemory || r.unchanged) && _memory != null) return (memos: {..._memory!}, stale: false);
    final m = _parse(r.data);
    if (!r.fromCache) {
      _memory = m;
      _changes.add(null);
    }
    return (memos: {...m}, stale: r.fromCache);
  }

  /// Warms memory so the page opens with data and no loading: the disk cache at once (offline too), then the network.
  Future<void> prefetch() async {
    unawaited(_resumeUploads());
    if (_memory == null) {
      final r = await _api.get('/memos', cachedOnly: true);
      if (r.ok) _memory ??= _parse(r.data);
    }
    await fetch();
  }

  /// Saves one note; null deletes it. Images it no longer has (or all, with the note) are deleted from the server.
  Future<bool> save(String id, Memo? memo) => saveAll({id: memo});

  /// Saves several notes and folders in one request (a move or a new folder lands whole or not at all).
  Future<bool> saveAll(Map<String, Memo?> changes) async {
    final memos = {for (final e in changes.entries) e.key: e.value == null ? null : _withUploaded(e.value!)};
    final before = {for (final id in memos.keys) id: _stored(_memory?[id])};
    final ok = (await _api.send('PUT', '/memos', body: {for (final e in memos.entries) e.key: e.value?.toJson()})).ok;
    if (ok) {
      final m = {...?_memory};
      for (final e in memos.entries) {
        e.value == null ? m.remove(e.key) : m[e.key] = e.value!;
        before[e.key]!.difference(_stored(e.value)).forEach(discard);
      }
      _memory = m;
      _changes.add(null);
    }
    return ok;
  }

  static Set<String> _stored(Memo? m) => m == null ? {} : {...noteImages(m.body).where((s) => s.startsWith('att:'))};

  void forget() => _memory = null;

  /// Refreshes notes after Sora finishes writing a note through chat tools.
  StreamSubscription<void> followSora(Stream<({String kind, String text})> events) {
    var pending = false;
    return events.listen((e) {
      if (e.kind == 'tool' && e.text.contains('catatan')) {
        pending = true;
      } else if ((e.kind == 'changed' && (e.text == 'notes' || e.text == 'memos')) ||
          (e.kind == 'tool_result' && e.text.contains('catatan'))) {
        pending = false;
        unawaited(fetch(force: true));
      } else if (e.kind == 'done' && pending) {
        pending = false;
        unawaited(fetch(force: true));
      }
    });
  }

  static Memos _parse(Object? data) => data is Map ? {for (final e in data.entries) '${e.key}': Memo.fromJson(e.value)} : {};

  static const imageMimes = {'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'png': 'image/png', 'gif': 'image/gif', 'webp': 'image/webp', 'heic': 'image/heic'};

  /// Puts a picked image (`name` gives its kind, see [imageMimes]) in a note at once: its src (`local:<key>`) is
  /// ready to show now, while it is kept on disk and uploaded behind the scenes, retried until it is stored (after an
  /// app restart too). Then [uploaded] tells the open editor, and saved notes get its `att:` src.
  String addImage(String name, Uint8List bytes) {
    final ext = name.contains('.') ? name.split('.').last.toLowerCase() : 'jpg';
    final key = 'p${DateTime.now().microsecondsSinceEpoch}';
    final src = 'local:$key';
    remember(src, bytes);
    unawaited(() async {
      await _pending.keep(key, ext, bytes);
      await _upload('$key.$ext', bytes);
    }());
    return src;
  }

  /// `(local:<key>, att:<id>)` as each upload is stored.
  Stream<(String, String)> get uploaded => _uploaded.stream;
  final _uploaded = StreamController<(String, String)>.broadcast();

  /// Finished uploads, `local:<key>` → `att:<id>`, for notes saved with the placeholder.
  final _done = <String, String>{};
  final _uploading = <String>{};

  /// Best effort: no app folder (a test, a failing platform) only means nothing is waiting.
  Future<void> _resumeUploads() async {
    try {
      for (final w in await _pending.waiting()) {
        unawaited(_upload(w.name, w.bytes));
      }
    } catch (_) {}
  }

  Future<void> _upload(String file, Uint8List bytes) async {
    final key = file.split('.').first;
    if (!_uploading.add(key)) return;
    final mime = imageMimes[file.split('.').last] ?? 'application/octet-stream';
    for (var attempt = 0; ; attempt++) {
      if (_dropped.remove(key)) {
        _uploading.remove(key);
        await _pending.remove(file);
        return;
      }
      final id = await uploadImage(file, mime, bytes);
      if (id != null && _dropped.remove(key)) {
        _uploading.remove(key);
        await _pending.remove(file);
        return _deleteImage(id);
      }
      if (id != null) {
        final (local, att) = ('local:$key', 'att:$id');
        remember(att, bytes);
        _done[local] = att;
        _uploading.remove(key);
        await _pending.remove(file);
        // notes already saved with the placeholder, then the open editor
        for (final e in {...?_memory}.entries) {
          if (e.value.body.contains(local)) await save(e.key, e.value);
        }
        _uploaded.add((local, att));
        return;
      }
      await Future<void>.delayed(_retryAfter(attempt));
    }
  }

  /// Uploads given up on before they were stored (the image left the note first).
  final _dropped = <String>{};

  /// An image out of every note: deleted from the server, or, still uploading, never kept. Best effort: one left
  /// behind only costs storage.
  void discard(String src) {
    final att = src.startsWith('local:') ? _done[src] : src;
    if (att != null) {
      unawaited(_deleteImage(att.substring(4)));
    } else if (_uploading.contains(src.substring(6)) || !_done.containsKey(src)) {
      _dropped.add(src.substring(6));
    }
  }

  Future<void> _deleteImage(String id) async {
    _images.remove('att:$id');
    await _api.send('DELETE', '/attachments/$id');
  }

  Memo _withUploaded(Memo m) {
    var body = m.body;
    for (final e in _done.entries) {
      body = body.replaceAll('](${e.key})', '](${e.value})');
    }
    return body == m.body ? m : m.copyWith(body: body);
  }

  /// Stores an image for a note (`/attachments`, sealed per account); its id, or null when refused or offline.
  Future<String?> uploadImage(String name, String mime, List<int> bytes) async {
    final r = await _api.upload('/attachments', bytes, mime: mime, name: name);
    final id = r.data is Map ? (r.data as Map)['id'] : null;
    return r.ok && id is String ? id : null;
  }

  static const _maxAttImages = 20;

  void _evictOldestAttIfFull() {
    var attCount = 0;
    String? oldestAtt;
    for (final k in _images.keys) {
      if (k.startsWith('att:')) {
        oldestAtt ??= k;
        attCount++;
      }
    }
    if (attCount >= _maxAttImages && oldestAtt != null) {
      _images.remove(oldestAtt);
    }
  }

  /// An image's bytes by its src (`att:<id>`, fetched once per app run: files never change under an id; a failed fetch
  /// is tried again), or `local:<key>`, an upload still going from this phone (memory, else its file).
  Future<Uint8List?> image(String src) {
    final existing = _images.remove(src);
    if (existing != null) return _images[src] = existing;
    if (src.startsWith('att:')) {
      _evictOldestAttIfFull();
      return _images[src] = _api.download('/attachments/${src.substring(4)}').then((r) {
        if (r.$2 == null) _images.remove(src);
        return r.$2;
      });
    }
    return _images[src] = _pendingBytes(src.substring(6));
  }

  /// A `local:` image after a restart: its file still waiting to upload.
  Future<Uint8List?> _pendingBytes(String key) async {
    for (final w in await _pending.waiting()) {
      if (w.name.startsWith('$key.')) return w.bytes;
    }
    return null;
  }

  /// Keeps an image's bytes under `src`: one just picked (shown before its upload ends), then under its `att:` id.
  void remember(String src, Uint8List bytes) {
    _images.remove(src);
    if (src.startsWith('att:')) _evictOldestAttIfFull();
    _images[src] = Future.value(bytes);
  }

  final _images = <String, Future<Uint8List?>>{};
}
