// The account's stored conversations (`/sessions`, sealed per account; the chat writes them after each turn)
// for the drawer's list, and the team-readable feedback on a reply.
import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/config.dart';
import '../../../core/platform.dart';

import '../../../core/network/api_client.dart';
import '../../../core/paging.dart';

class SessionSummary {
  const SessionSummary({
    required this.id,
    required this.title,
    required this.updated,
    required this.device,
    this.archived = false,
    this.searchText = '',
  });
  final String id;

  /// Sora's title for it, else the first thing the user said, trimmed.
  final String title;

  /// Last activity, Unix seconds.
  final int updated;
  final String device;

  /// Hidden from the drawer, listed on the Archive page, still readable by Sora.
  final bool archived;

  /// The untruncated title and the first thing said, for the search (what shows is cut to fit).
  final String searchText;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SessionSummary &&
          id == other.id &&
          title == other.title &&
          updated == other.updated &&
          device == other.device &&
          archived == other.archived &&
          searchText == other.searchText;

  @override
  int get hashCode => Object.hash(id, title, updated, device, archived, searchText);
}

class SessionsRepository {
  SessionsRepository(this._api);
  final ApiClient _api;

  /// The raw body last read, so archiving rewrites the stored object whole.
  Map<String, Object?>? _memory;

  /// The first page last read per side, for a page's first frame before the network answers.
  final _pages = <bool, CursorPage<SessionSummary>>{};
  final _changes = StreamController<void>.broadcast();
  final _pageUpdates = StreamController<bool>.broadcast();

  /// Emits whenever sessions are mutated (archived, restored, deleted, or a chat turn completes).
  Stream<void> get changes => _changes.stream;

  /// Emits `archived` (false = drawer, true = archive) whenever the first page snapshot updates from network.
  Stream<bool> get pageUpdates => _pageUpdates.stream;

  /// Where the drawer's first page waits between launches, so a reload lists it before the server answers.
  static const _firstPageKey = 'sessions.first_page';

  /// Signed out: the next account must not see this one's conversations.
  void forget() {
    _memory = null;
    _pages.clear();
    unawaited(_keep(null));
  }

  /// Saves (or with null drops) the copy for the next launch; a device without storage just loads it slower.
  Future<void> _keep(String? json) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      json == null ? await prefs.remove(_firstPageKey) : await prefs.setString(_firstPageKey, json);
    } catch (_) {}
  }

  /// The drawer's first page as the last launch saw it, shown at once while the server is asked again.
  Future<void> restore() async {
    if (_pages[false] != null) return;
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_firstPageKey);
      if (raw == null || _pages[false] != null) return;
      final body = jsonDecode(raw) as Map<String, Object?>;
      _pages[false] = _parse(body);
      _pageUpdates.add(false);
    } catch (_) {} // a copy this version cannot read is simply not shown
  }

  CursorPage<SessionSummary> _parse(Map<dynamic, dynamic> body) => CursorPage(
    [
      for (final s in (body['items'] as List? ?? const []))
        if (s is Map)
          SessionSummary(
            id: '${s['id']}',
            title: '${s['title'] ?? ''}',
            updated: (s['updated'] as num?)?.toInt() ?? 0,
            device: '${s['device'] ?? ''}',
            archived: s['archived'] == true,
          ),
    ],
    next: body['next_cursor'] as String?,
  );

  /// Refreshes session lists after Sora completes a turn (not on local session opens).
  StreamSubscription<void> followSora(Stream<({String kind, String text})> events) => events
      .where((e) => e.kind == 'done')
      .listen((_) {
        _api.invalidate('/sessions');
        _changes.add(null);
      });

  /// The drawer's or the archive's list, newest activity first and without turns: one page at a time, so a long
  /// history opens at once and older talks load as the list is scrolled (`/sessions/page`, the whole map stays for
  /// the Rust core and older apps). Null when the page could not be read.
  Future<CursorPage<SessionSummary>?> page({bool archived = false, String? cursor, int limit = 30, bool force = false}) async {
    final query = 'limit=$limit&archived=${archived ? 1 : 0}${cursor == null ? '' : '&cursor=${Uri.encodeQueryComponent(cursor)}'}';
    final r = await _api.get('/sessions/page?$query', force: force);
    if (!r.ok || r.data is! Map) return null;
    if (cursor == null && (r.fromMemory || r.unchanged) && _pages[archived] != null) return _pages[archived];
    final body = r.data as Map;
    final result = _parse(body);
    if (cursor == null) {
      _pages[archived] = result;
      if (!r.fromCache) _pageUpdates.add(archived);
      if (!archived && !r.fromCache) {
        unawaited(_keep(jsonEncode(body)));
      }
    }
    return result;
  }

  /// Every conversation on one side with the first thing said, for the search (the drawer pages instead); null
  /// offline with nothing read yet.
  Future<List<SessionSummary>?> list({bool archived = false}) async {
    final all = await _fresh();
    return all == null ? null : summarize(all).where((s) => s.archived == archived).toList();
  }

  /// The first page last read, shown while the page's own first request is on its way.
  List<SessionSummary>? pageSnapshot({bool archived = false}) => _pages[archived]?.items;

  /// The full first [CursorPage] last read for [archived], including its pagination cursor.
  CursorPage<SessionSummary>? firstPage({bool archived = false}) => _pages[archived];

  /// Marks `id` archived (or back) in its stored object; false when it is gone or offline.
  Future<bool> setArchived(String id, bool archived) async {
    final all = await _fresh(force: true);
    final stored = all?[id];
    if (stored is! Map) return false;
    final next = {...stored, 'archived': archived};
    final ok = (await _api.send('PUT', '/sessions', body: {id: next})).ok;
    if (ok) {
      _memory = {...?all, id: next};
      _pages.clear();
      _changes.add(null);
    }
    return ok;
  }

  /// Removes `id` from the account's stored conversations; false when not sent.
  Future<bool> delete(String id) async {
    final ok = (await _api.send('PUT', '/sessions', body: {id: null})).ok;
    if (ok) {
      _memory?.remove(id);
      _pages.clear();
      _changes.add(null);
    }
    return ok;
  }

  Future<Map<String, Object?>?> _fresh({bool force = false}) async {
    final r = await _api.get('/sessions', force: force);
    if (r.ok && r.data is Map) return _memory = (r.data as Map).cast<String, Object?>();
    return _memory;
  }

  /// Thumbs up/down on reply `message` with its exchange, unsealed for the team (no email). False = not sent.
  Future<bool> rate({
    required String message,
    required String rating,
    required String question,
    required String answer,
  }) async {
    final r = await _api.send(
      'POST',
      '/feedback',
      body: {
        'message': message.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_'),
        'rating': rating,
        'question': question,
        'answer': answer,
        'model': soraModel,
        'platform': platformName,
      },
    );
    return r.ok;
  }

  /// The `/sessions` body as the drawer lists it.
  static List<SessionSummary> summarize(Map<String, Object?> all) {
    final out = <SessionSummary>[];
    for (final MapEntry(:key, :value) in all.entries) {
      if (value is! Map) continue;
      final turns = (value['turns'] as List?) ?? const [];
      final first = turns
          .whereType<Map>()
          .where((t) => t['role'] == 'user')
          .map((t) => '${t['text']}'.trim())
          .firstOrNull;
      if (first == null || first.isEmpty) continue; // nothing said yet
      final started = (value['started'] as num?)?.toInt() ?? 0;
      // Sora's title once made; before that the first thing said
      final title = (value['title'] as String?) ?? first;
      out.add(
        SessionSummary(
          id: key,
          title: title.length > 60 ? '${title.substring(0, 59).trimRight()}…' : title,
          updated: (value['updated'] as num?)?.toInt() ?? started,
          device: '${value['device'] ?? ''}',
          archived: value['archived'] == true,
          searchText: '$title $first',
        ),
      );
    }
    return out..sort((a, b) => b.updated.compareTo(a.updated));
  }
}
