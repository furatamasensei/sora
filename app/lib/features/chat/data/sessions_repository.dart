// The account's stored conversations (`/sessions`, sealed per account; the Rust agent writes them after each turn)
// for the drawer's list, and the team-readable feedback on a reply.
import 'dart:io';

import '../../../core/config.dart';
import '../../../core/network/api_client.dart';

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
}

class SessionsRepository {
  SessionsRepository(this._api);
  final ApiClient _api;

  /// The raw body last read, so archiving rewrites the stored object whole.
  Map<String, Object?>? _memory;

  /// Newest activity first, active or archived only; null when nothing was ever read (signed out, offline).
  Future<List<SessionSummary>?> list({bool archived = false}) async {
    final r = await _api.get('/sessions');
    if (r.ok && r.data is Map) _memory = (r.data as Map).cast<String, Object?>();
    final all = _memory;
    return all == null ? null : summarize(all).where((s) => s.archived == archived).toList();
  }

  /// Signed out: the next account must not see this one's conversations.
  void forget() => _memory = null;

  /// Archived conversations already read this run, for a page's first frame before the network answers.
  List<SessionSummary>? get archivedSnapshot =>
      _memory == null ? null : summarize(_memory!).where((s) => s.archived).toList();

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
