// The account's to-do lists on the Sorarin server (`/notes`; Sora's `daftar` writes the same). Reads come from
// memory (prefetched at sign-in), then the disk cache, then the network; a change is applied to the server's latest
// copy so one made meanwhile by Sora or another device is kept.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/network/api_client.dart';
import '../../reminders/data/todo_reminders.dart';
import 'todo_filter.dart';
import 'todo_item.dart';

class TodoRepository {
  TodoRepository(this._api);
  final ApiClient _api;
  TodoLists? _memory;
  final _changes = StreamController<void>.broadcast();

  /// Emits whenever lists or settings change from a fetch, local write, or Sora event.
  Stream<void> get changes => _changes.stream;

  /// The overview's filter as last chosen on this device (read by the prefetch, so a page starts with it).
  TodoFilter filter = const TodoFilter();
  static const _filterKey = 'todo_filter';

  Future<void> saveFilter(TodoFilter f) async {
    filter = f;
    await (await SharedPreferences.getInstance()).setString(_filterKey, jsonEncode(f.toJson()));
  }

  /// Completes once memory holds the lists (from disk or network): the to-do page can be warmed up then.
  Future<void> get warm => _warm.future;
  final _warm = Completer<void>();

  /// The account's settings as last seen (order, tag colours, list meta live there).
  Map<String, Object?>? _settings;

  /// Everything a to-do page needs for its first frame, from memory; null before anything is known.
  ({TodoLists lists, List<String> order, Map<String, String> tags, Map<String, TodoMeta> meta})? get snapshot {
    final m = _memory;
    if (m == null) return null;
    return (lists: _copy(m), order: _orderOf(_settings), tags: _tagsOf(_settings) ?? <String, String>{}, meta: _metaOf(_settings));
  }

  /// What is known now without waiting: memory, else the disk cache; null when neither has anything.
  Future<TodoLists?> cached() async {
    if (_memory != null) return _copy(_memory!);
    final r = await _api.get('/notes', cachedOnly: true);
    return r.ok ? _parse(r.data) : null;
  }

  /// The server's lists (the cached copy when offline); null when there is nothing at all.
  Future<({TodoLists lists, bool stale})?> fetch({bool force = false}) async {
    final r = await _api.get('/notes', force: force);
    if (!r.ok) return null;
    if ((r.fromMemory || r.unchanged) && _memory != null) return (lists: _copy(_memory!), stale: false);
    final lists = _parse(r.data);
    if (!r.fromCache) {
      _memory = lists;
      _changes.add(null);
      // a due task's phone notification follows the server's copy, without opening the to-do page
      unawaited(TodoReminders.sync(lists));
    }
    return (lists: _copy(lists), stale: r.fromCache);
  }

  /// Warms memory so a page opens with data and no loading: the disk cache at once (offline too), then the network.
  Future<void> prefetch() async {
    final saved = (await SharedPreferences.getInstance()).getString(_filterKey);
    if (saved != null) filter = TodoFilter.fromJson(jsonDecode(saved));
    if (_memory == null) {
      final r = await _api.get('/notes', cachedOnly: true);
      if (r.ok) _memory ??= _parse(r.data);
    }
    if (_settings == null) {
      final r = await _api.get('/settings', cachedOnly: true);
      if (r.ok && r.data is Map) _settings ??= Map<String, Object?>.from(r.data as Map);
    }
    if (_memory != null && !_warm.isCompleted) _warm.complete();
    await Future.wait([fetch(), _fetchSettings()]);
    if (_memory != null && !_warm.isCompleted) _warm.complete();
  }

  /// The settings from the network (kept in memory), else the cached copy; null when neither has them.
  Future<Map<String, Object?>?> _fetchSettings({bool force = false}) async {
    final r = await _api.get('/settings', force: force);
    if (!r.ok || r.data is! Map) return null;
    if ((r.fromMemory || r.unchanged) && _settings != null) return _settings;
    final m = Map<String, Object?>.from(r.data as Map);
    if (!r.fromCache) {
      _settings = m;
      _changes.add(null);
    }
    return m;
  }

  void _remember(String key, Object value) {
    _settings = {...?_settings, key: value};
    _changes.add(null);
  }

  /// Applies `change` to the latest copy of list `name` and saves it; the saved list, or null on failure.
  Future<List<TodoItem>?> update(String name, List<TodoItem> Function(List<TodoItem>) change) async {
    final latest = await fetch(force: true);
    if (latest == null || latest.stale) return null; // never overwrite with an offline copy
    final next = change([...?latest.lists[name]]);
    final r = await _api.send('PUT', '/notes', body: {name: [for (final i in next) i.toJson()]});
    if (!r.ok) return null;
    final serverList = r.data is Map ? (r.data as Map)[name] : null;
    final saved = serverList is List ? [for (final i in serverList) TodoItem.fromJson(i)] : next;
    _memory = {...?_memory, name: saved};
    _changes.add(null);
    unawaited(TodoReminders.sync(_memory!));
    return saved;
  }

  /// The lists' order as the user arranged it (in the account's settings, so every device has it); empty when none.
  Future<List<String>> order({bool force = false}) async => _orderOf(await _fetchSettings(force: force));

  /// [order], [tags] and [meta] as last seen: memory, else the disk cache (no network).
  Future<Map<String, Object?>?> _cachedSettings() async {
    if (_settings != null) return _settings;
    final r = await _api.get('/settings', cachedOnly: true);
    return r.ok && r.data is Map ? Map<String, Object?>.from(r.data as Map) : null;
  }

  Future<List<String>> cachedOrder() async => _orderOf(await _cachedSettings());
  Future<Map<String, String>> cachedTags() async => _tagsOf(await _cachedSettings()) ?? <String, String>{};
  Future<Map<String, TodoMeta>> cachedMeta() async => _metaOf(await _cachedSettings());

  static List<String> _orderOf(Map<String, Object?>? s) {
    final o = s?['todo_order'];
    return o is List ? [for (final n in o) '$n'] : const [];
  }

  /// Saves the lists' order; false when it did not reach the server.
  Future<bool> saveOrder(List<String> names) async {
    final ok = (await _api.send('PUT', '/settings', body: {'todo_order': names})).ok;
    if (ok) _remember('todo_order', names);
    return ok;
  }

  /// The account's tags and their colours (name -> `#RRGGBB`), from its settings; empty when none.
  Future<Map<String, String>> tags({bool force = false}) async => await _settingsTags(force: force) ?? <String, String>{};

  Future<Map<String, String>?> _settingsTags({bool force = false}) async {
    final m = await _fetchSettings(force: force);
    return m == null ? null : _tagsOf(m) ?? <String, String>{};
  }

  static Map<String, String>? _tagsOf(Map<String, Object?>? s) {
    final o = s?['todo_tags'];
    return o is Map ? {for (final e in o.entries) '${e.key}': '${e.value}'} : null;
  }

  /// Saves the tag colours; false when it did not reach the server.
  Future<bool> saveTags(Map<String, String> tags) async {
    final ok = (await _api.send('PUT', '/settings', body: {'todo_tags': tags})).ok;
    if (ok) _remember('todo_tags', tags);
    return ok;
  }

  /// Removes a tag from the account's colours and from every list's items (one save); false on failure.
  Future<bool> deleteTag(String name) async {
    final latest = await fetch(force: true);
    if (latest == null || latest.stale) return false;
    final updatedLists = <String, List<TodoItem>>{
      for (final e in latest.lists.entries)
        e.key: [
          for (final i in e.value)
            i.tags.contains(name) ? i.copyWith(tags: i.tags.where((t) => t != name).toList()) : i,
        ],
    };
    final changed = <String, List<Object?>>{
      for (final e in latest.lists.entries)
        if (e.value.any((i) => i.tags.contains(name)))
          e.key: [for (final i in updatedLists[e.key]!) i.toJson()],
    };
    if (changed.isNotEmpty) {
      if (!(await _api.send('PUT', '/notes', body: changed)).ok) return false;
      _memory = updatedLists;
      _changes.add(null);
    }
    final tags = await _settingsTags(force: true);
    if (tags == null) return false;
    return saveTags(tags..remove(name));
  }

  /// Each parent list's own deadline and tags, from the account's settings; empty when none.
  Future<Map<String, TodoMeta>> meta({bool force = false}) async => _metaOf(await _fetchSettings(force: force));

  static Map<String, TodoMeta> _metaOf(Map<String, Object?>? s) {
    final o = s?['todo_meta'];
    return o is Map ? {for (final e in o.entries) '${e.key}': TodoMeta.fromJson(e.value)} : <String, TodoMeta>{};
  }

  /// Saves the parent lists' deadlines and tags; false when it did not reach the server.
  Future<bool> saveMeta(Map<String, TodoMeta> meta) async {
    final body = {for (final e in meta.entries) if (!e.value.isEmpty) e.key: e.value.toJson()};
    final ok = (await _api.send('PUT', '/settings', body: {'todo_meta': body})).ok;
    if (ok) _remember('todo_meta', body);
    return ok;
  }

  void forget() {
    _memory = null;
    _settings = null;
  }

  /// Sora changed a to-do list (`ChatEvent` kind `changed`, text `todo`): refresh memory so pages stay current.
  StreamSubscription<void> followSora(Stream<({String kind, String text})> events) =>
      events.where((e) => e.kind == 'changed' && e.text == 'todo').listen((_) => unawaited(fetch(force: true)));

  static TodoLists _parse(Object? data) => data is Map
      ? {for (final e in data.entries) '${e.key}': [for (final i in (e.value as List? ?? const [])) TodoItem.fromJson(i)]}
      : {};

  static TodoLists _copy(TodoLists l) => {for (final e in l.entries) e.key: [...e.value]};

  /// Stores a file on the server for a task; null when it was refused or the network is down.
  Future<TodoAttachment?> uploadAttachment(String name, String mime, List<int> bytes) async {
    final r = await _api.upload('/attachments', bytes, mime: mime, name: name);
    final id = r.data is Map ? (r.data as Map)['id'] : null;
    return r.ok && id is String ? TodoAttachment(id: id, name: name, mime: mime) : null;
  }

  Future<Uint8List?> downloadAttachment(TodoAttachment a) async => (await _api.download('/attachments/${a.id}')).$2;

  static const _maxPreviews = 30;

  /// An attachment's bytes for its preview card, fetched once per app run (files never change under an id).
  Future<Uint8List?> preview(TodoAttachment a) {
    final id = a.id;
    if (id == null) return Future.value();
    final existing = _previews.remove(id);
    if (existing != null) return _previews[id] = existing;
    if (_previews.length >= _maxPreviews) {
      _previews.remove(_previews.keys.first);
    }
    return _previews[id] = downloadAttachment(a).then((b) {
      if (b == null) _previews.remove(id); // a failed fetch is tried again next time
      return b;
    });
  }

  final _previews = <String, Future<Uint8List?>>{};

  /// Best effort: a file left behind only costs storage.
  Future<void> deleteAttachment(String id) async => _api.send('DELETE', '/attachments/$id');
}
