// The account's stored conversations (`/sessions`, sealed per account; the Rust agent writes them after each turn)
// for the drawer's list, and the team-readable feedback on a reply.
import 'dart:io';

import '../../../core/config.dart';
import '../../../core/network/api_client.dart';
import '../../../core/paging.dart';

class SessionSummary {
  const SessionSummary({
    required this.id,
    required this.title,
    required this.updated,
    required this.device,
    this.archived = false,
  });
  final String id;

  /// Sora's title for it, else the first thing the user said, trimmed.
  final String title;

  /// Last activity, Unix seconds.
  final int updated;
  final String device;

  /// Hidden from the drawer, listed on the Archive page, still readable by Sora.
  final bool archived;
}

class SessionsRepository {
  SessionsRepository(this._api);
  final ApiClient _api;

  /// The raw body last read, so archiving rewrites the stored object whole.
  Map<String, Object?>? _memory;

  /// The first page last read per side, for a page's first frame before the network answers.
  final _pages = <bool, List<SessionSummary>>{};

  /// Signed out: the next account must not see this one's conversations.
  void forget() {
    _memory = null;
    _pages.clear();
  }

  /// The drawer's or the archive's list, newest activity first and without turns: one page at a time, so a long
  /// history opens at once and older talks load as the list is scrolled (`/sessions/page`, the whole map stays for
  /// the Rust core and older apps). Null when the page could not be read.
  Future<CursorPage<SessionSummary>?> page({bool archived = false, String? cursor, int limit = 30}) async {
    final query = 'limit=$limit&archived=${archived ? 1 : 0}${cursor == null ? '' : '&cursor=${Uri.encodeQueryComponent(cursor)}'}';
    final r = await _api.get('/sessions/page?$query');
    if (!r.ok || r.data is! Map) return null;
    final body = r.data as Map;
    final items = [
      for (final s in (body['items'] as List? ?? const []))
        if (s is Map)
          SessionSummary(
            id: '${s['id']}',
            title: '${s['title'] ?? ''}',
            updated: (s['updated'] as num?)?.toInt() ?? 0,
            device: '${s['device'] ?? ''}',
            archived: s['archived'] == true,
          ),
    ];
    if (cursor == null) _pages[archived] = items;
    return CursorPage(items, next: body['next_cursor'] as String?);
  }

  /// The first page last read, shown while the page's own first request is on its way.
  List<SessionSummary>? pageSnapshot({bool archived = false}) => _pages[archived];

  /// Marks `id` archived (or back) in its stored object; false when it is gone or offline.
  Future<bool> setArchived(String id, bool archived) async {
    final all = await _fresh();
    final stored = all?[id];
    if (stored is! Map) return false;
    final next = {...stored, 'archived': archived};
    final ok = (await _api.send('PUT', '/sessions', body: {id: next})).ok;
    if (ok) _memory = {...?all, id: next};
    return ok;
  }

  /// Removes `id` from the account's stored conversations; false when not sent.
  Future<bool> delete(String id) async {
    final ok = (await _api.send('PUT', '/sessions', body: {id: null})).ok;
    if (ok) _memory?.remove(id);
    return ok;
  }

  Future<Map<String, Object?>?> _fresh() async {
    final r = await _api.get('/sessions');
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
        'platform': Platform.operatingSystem,
      },
    );
    return r.ok;
  }
}
