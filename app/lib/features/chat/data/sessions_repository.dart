// The account's stored conversations (`/sessions`, sealed per account; the Rust agent writes them after each turn)
// for the drawer's list, and the team-readable feedback on a reply.
import 'dart:io';

import '../../../core/config.dart';
import '../../../core/network/api_client.dart';

class SessionSummary {
  const SessionSummary({required this.id, required this.title, required this.updated, required this.device});
  final String id;

  /// Sora's title for it, else the first thing the user said, trimmed.
  final String title;

  /// Last activity, Unix seconds.
  final int updated;
  final String device;
}

class SessionsRepository {
  SessionsRepository(this._api);
  final ApiClient _api;

  /// Newest activity first; null when the list could not be read (signed out, offline).
  Future<List<SessionSummary>?> list() async {
    final r = await _api.get('/sessions');
    if (!r.ok || r.data is! Map) return null;
    return summarize((r.data as Map).cast<String, Object?>());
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
        ),
      );
    }
    return out..sort((a, b) => b.updated.compareTo(a.updated));
  }
}
