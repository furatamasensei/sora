// Settings that follow the account (the owner's voiceprint, "Bacakan jawaban"): pulled at launch, so a second
// device skips recording the voice; pushed whenever they change here. The server keeps them encrypted.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:shared_preferences/shared_preferences.dart';

import 'session.dart';

typedef ApiCall = Future<(int, dynamic)> Function(String method, String path, {Object? body});

/// What the account holds as far as this app knows: a value equal to it is not sent again (no echo).
final _known = <String, Object?>{};
Timer? _flush;

/// Changes not yet on the server, kept across launches: they win over the account's (older) copy.
const _unsentKey = 'settings_unsent';

/// The settings in [update] worth sending: changed from [known], and never an empty (forgotten) voiceprint.
Map<String, Object?> unsent(Map<String, Object?> known, Map<String, Object?> update) => {
  for (final e in update.entries)
    if (known[e.key] != e.value && !(e.key == 'voiceprint' && e.value == '')) e.key: e.value,
};

Future<Map<String, Object?>> _readUnsent() async {
  final s = (await SharedPreferences.getInstance()).getString(_unsentKey);
  return s == null ? {} : (jsonDecode(s) as Map).cast<String, Object?>();
}

Future<void> _writeUnsent(Map<String, Object?> m) async =>
    (await SharedPreferences.getInstance()).setString(_unsentKey, jsonEncode(m));

/// Sends what is waiting; on failure it stays waiting.
Future<void> flushSettings({ApiCall call = api}) async {
  final body = await _readUnsent();
  if (body.isEmpty) return;
  try {
    final (status, _) = await call('PUT', '/settings', body: body);
    if (status != 200) return;
    _known.addAll(body);
    // a change saved while the PUT was out stays waiting
    final now = await _readUnsent()..removeWhere((k, v) => body[k] == v);
    await _writeUnsent(now);
  } catch (e) {
    debugPrint('pengaturan akun: $e');
  }
}

/// The account's settings with this device's unsent changes on top; null when there are none and the server has
/// none or can't be reached in time.
Future<Map<String, Object?>?> pullSettings({ApiCall call = api}) async {
  Map<String, Object?>? account;
  try {
    await flushSettings(call: call).timeout(const Duration(seconds: 5));
    final (status, body) = await call('GET', '/settings').timeout(const Duration(seconds: 5));
    if (status == 200 && body is Map) {
      account = body.cast<String, Object?>();
      _known.addAll(account);
    }
  } catch (e) {
    debugPrint('pengaturan akun: $e');
  }
  final waiting = await _readUnsent();
  if (account == null && waiting.isEmpty) return null;
  return {...?account, ...waiting};
}

/// Saves what changed for sending, then sends it a second after the last change (a dragged slider saves on
/// every step).
Future<void> pushSettings(Map<String, Object?> update, {ApiCall call = api}) async {
  final changed = unsent(_known, update);
  if (changed.isEmpty) return;
  await _writeUnsent({...await _readUnsent(), ...changed});
  _flush?.cancel();
  _flush = Timer(const Duration(seconds: 1), () => flushSettings(call: call));
}
