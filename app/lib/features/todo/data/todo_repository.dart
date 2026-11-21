// The account's to-do lists on the Sorarin server (`/notes`; Sora's `daftar` writes the same). Reads come from
// memory (prefetched at sign-in), then the disk cache, then the network; a change is applied to the server's latest
// copy so one made meanwhile by Sora or another device is kept.
import 'dart:typed_data';

import '../../../core/network/api_client.dart';
import 'todo_item.dart';

class TodoRepository {
  TodoRepository(this._api);
  final ApiClient _api;
  TodoLists? _memory;

  /// What is known now without waiting: memory, else the disk cache; null when neither has anything.
  Future<TodoLists?> cached() async {
    if (_memory != null) return _copy(_memory!);
    final r = await _api.get('/notes', cachedOnly: true);
    return r.ok ? _parse(r.data) : null;
  }

  /// The server's lists (the cached copy when offline); null when there is nothing at all.
  Future<({TodoLists lists, bool stale})?> fetch() async {
    final r = await _api.get('/notes');
    if (!r.ok) return null;
    final lists = _parse(r.data);
    if (!r.fromCache) _memory = lists;
    return (lists: _copy(lists), stale: r.fromCache);
  }

  /// Warms memory and the cache so a page opens with data.
  Future<void> prefetch() async => fetch();

  /// Applies `change` to the latest copy of list `name` and saves it; the saved list, or null on failure.
  Future<List<TodoItem>?> update(String name, List<TodoItem> Function(List<TodoItem>) change) async {
    final latest = await fetch();
    if (latest == null || latest.stale) return null; // never overwrite with an offline copy
    final next = change([...?latest.lists[name]]);
    final r = await _api.send('PUT', '/notes', body: {name: [for (final i in next) i.toJson()]});
    if (!r.ok) return null;
    _memory = {...?_memory, name: next};
    return next;
  }

  /// The lists' order as the user arranged it (in the account's settings, so every device has it); empty when none.
  Future<List<String>> order() async => _order(await _api.get('/settings'));

  /// [order], [tags] and [meta] as the last visit saw them (disk cache, no network), so a page reopens without its
  /// lists jumping into place or their chips popping in.
  Future<List<String>> cachedOrder() async => _order(await _api.get('/settings', cachedOnly: true));
  Future<Map<String, String>> cachedTags() async => _tags(await _api.get('/settings', cachedOnly: true)) ?? <String, String>{};
  Future<Map<String, TodoMeta>> cachedMeta() async => _meta(await _api.get('/settings', cachedOnly: true));

  static List<String> _order(ApiResponse r) {
    final o = r.ok && r.data is Map ? (r.data as Map)['todo_order'] : null;
    return o is List ? [for (final n in o) '$n'] : const [];
  }

  /// Saves the lists' order; false when it did not reach the server.
  Future<bool> saveOrder(List<String> names) async => (await _api.send('PUT', '/settings', body: {'todo_order': names})).ok;

  /// The account's tags and their colours (name -> `#RRGGBB`), from its settings; empty when none.
  Future<Map<String, String>> tags() async => await _settingsTags() ?? <String, String>{};

  Future<Map<String, String>?> _settingsTags() async => _tags(await _api.get('/settings'));

  static Map<String, String>? _tags(ApiResponse r) {
    if (!r.ok) return null;
    final o = r.data is Map ? (r.data as Map)['todo_tags'] : null;
    return o is Map ? {for (final e in o.entries) '${e.key}': '${e.value}'} : <String, String>{};
  }

  /// Saves the tag colours; false when it did not reach the server.
  Future<bool> saveTags(Map<String, String> tags) async => (await _api.send('PUT', '/settings', body: {'todo_tags': tags})).ok;

  /// Removes a tag from the account's colours and from every list's items (one save); false on failure.
  Future<bool> deleteTag(String name) async {
    final latest = await fetch();
    if (latest == null || latest.stale) return false;
    final changed = <String, List<Object?>>{
      for (final e in latest.lists.entries)
        if (e.value.any((i) => i.tags.contains(name)))
          e.key: [for (final i in e.value) i.copyWith(tags: i.tags.where((t) => t != name).toList()).toJson()],
    };
    if (changed.isNotEmpty && !(await _api.send('PUT', '/notes', body: changed)).ok) return false;
    final tags = await _settingsTags();
    if (tags == null) return false;
    return saveTags(tags..remove(name));
  }

  /// Each parent list's own deadline and tags, from the account's settings; empty when none.
  Future<Map<String, TodoMeta>> meta() async => _meta(await _api.get('/settings'));

  static Map<String, TodoMeta> _meta(ApiResponse r) {
    final o = r.ok && r.data is Map ? (r.data as Map)['todo_meta'] : null;
    return o is Map ? {for (final e in o.entries) '${e.key}': TodoMeta.fromJson(e.value)} : <String, TodoMeta>{};
  }

  /// Saves the parent lists' deadlines and tags; false when it did not reach the server.
  Future<bool> saveMeta(Map<String, TodoMeta> meta) async => (await _api.send('PUT', '/settings', body: {
    'todo_meta': {for (final e in meta.entries) if (!e.value.isEmpty) e.key: e.value.toJson()},
  })).ok;

  void forget() => _memory = null;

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

  /// Best effort: a file left behind only costs storage.
  Future<void> deleteAttachment(String id) async => _api.send('DELETE', '/attachments/$id');
}
