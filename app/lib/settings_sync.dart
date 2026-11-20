// Settings that follow the account (the owner's voiceprint, "Bacakan jawaban"): pulled at launch, so a second
// device skips recording the voice; pushed whenever they change here. The server keeps them encrypted.
import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;

import 'session.dart';

/// What the account holds as far as this app knows: a value equal to it is not sent again (no echo).
final _known = <String, Object?>{};
final _pending = <String, Object?>{};
Timer? _flush;

/// The settings in [update] worth sending: changed from [known], and never an empty (forgotten) voiceprint.
Map<String, Object?> unsent(Map<String, Object?> known, Map<String, Object?> update) => {
  for (final e in update.entries)
    if (known[e.key] != e.value && !(e.key == 'voiceprint' && e.value == '')) e.key: e.value,
};

/// The account's settings, or null when there are none, or the server can't be reached in time.
Future<Map<String, Object?>?> pullSettings() async {
  try {
    final (status, body) = await api('GET', '/settings').timeout(const Duration(seconds: 5));
    if (status != 200 || body is! Map) return null;
    final m = body.cast<String, Object?>();
    _known.addAll(m);
    return m;
  } catch (e) {
    debugPrint('pengaturan akun: $e');
    return null;
  }
}

/// Sends what changed, a second after the last change (a dragged slider saves on every step).
void pushSettings(Map<String, Object?> update) {
  _pending.addAll(unsent(_known, update));
  if (_pending.isEmpty) return;
  _flush?.cancel();
  _flush = Timer(const Duration(seconds: 1), () async {
    final body = Map.of(_pending);
    _pending.clear();
    try {
      final (status, _) = await api('PUT', '/settings', body: body);
      if (status == 200) _known.addAll(body);
    } catch (e) {
      debugPrint('pengaturan akun: $e'); // offline: the next change sends again
    }
  });
}
