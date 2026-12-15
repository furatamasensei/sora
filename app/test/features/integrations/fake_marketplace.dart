import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:sora/core/storage/session_store.dart';
import 'package:sora/features/auth/data/google_auth.dart';
import 'package:sora/features/auth/data/profile.dart';

/// A signed-in session without a real store.
class MemSessions implements SessionStore {
  @override
  Future<String?> read() async => 'tok';
  @override
  Future<String?> account() async => null;
  @override
  Future<int?> expiresAt() async => null;
  @override
  Future<void> write(String t, {String? account, int? expiresAt}) async {}
  @override
  Future<void> clear() async {}
}

/// Google's own screen: returns [code] (null = the owner closed it) and records every scope asked for.
class FakeGoogle implements GoogleAuth {
  FakeGoogle([this.code]);
  String? code;
  final asked = <List<String>>[];

  @override
  Future<String?> serverAuthCode(List<String> scopes, {bool signedIn = false}) async {
    asked.add(scopes);
    return code;
  }
  @override
  bool get cancellable => false;
  @override
  void cancel() {}
  @override
  Future<Profile?> quietProfile() async => null;
  @override
  Future<GoogleIdentity?> quietSignIn() async => null;
  @override
  Future<GoogleIdentity> signIn() => throw UnimplementedError();
  @override
  Future<void> signOut() async {}
  @override
  Future<void> prepareSignIn() async {}
  @override
  Stream<GoogleIdentity>? get signInEvents => null;
}

Map<String, Object?> tool(String id, {bool installed = false, String health = 'ok', String? account}) => {
  'id': id,
  'installed': installed,
  'health': health,
  'account': account,
  'installed_at': installed ? 1733100000 : null,
};

/// The Sorarin server's integrations routes over the five tools in [tools], in list order.
class FakeServer implements HttpClientAdapter {
  FakeServer(this.tools);

  final Map<String, Map<String, Object?>> tools;
  final calls = <String>[];
  int localOnly = 0;
  int sent = 2, received = 1;
  bool fail = false;
  bool failRemove = false;

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<List<int>>? body, Future<void>? cancel) async {
    calls.add('${o.method} ${o.path}');
    final raw = body == null ? '' : await utf8.decodeStream(body);
    if (fail) return _json(503, {'error': 'down'});
    if (o.path == '/integrations' && o.method == 'GET') return _json(200, {'tools': tools.values.toList()});
    if (o.path == '/integrations/calendar/sync-offer') return _json(200, {'local_only': localOnly});
    if (o.path == '/agenda/sync') return _json(200, {'sent': sent, 'received': received});
    if (o.path == '/integrations/install' && o.method == 'POST') {
      for (final t in tools.values) {
        t['installed'] = true;
      }
      return _json(200, {'tools': tools.values.toList()});
    }
    final install = RegExp(r'^/integrations/(\w+)/install$').firstMatch(o.path);
    if (install != null && o.method == 'POST') {
      final t = tools[install.group(1)!]!;
      if (raw.isEmpty) return _json(400, {'error': 'no code', 'code': 'integration_code_invalid'});
      t['installed'] = true;
      t['health'] = 'ok';
      t['account'] = 'sora@gmail.com';
      return _json(200, t);
    }
    final remove = RegExp(r'^/integrations/(\w+)$').firstMatch(o.path);
    if (remove != null && o.method == 'DELETE') {
      if (failRemove) return _json(502, {'error': 'Google is not reachable right now, try again', 'code': 'google_unavailable'});
      tools[remove.group(1)!]!['installed'] = false;
      return _json(200, {'ok': true});
    }
    return _json(404, {'error': 'not found'});
  }

  ResponseBody _json(int status, Object body) => ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  void close({bool force = false}) {}
}

/// The five tools in the server's order, with the states the test asks for.
Map<String, Map<String, Object?>> allTools({Map<String, bool> installed = const {}, Map<String, String> reconnect = const {}, String? account}) => {
  for (final id in ['calendar', 'sheets', 'docs', 'drive', 'gmail'])
    id: tool(id, installed: installed[id] == true, health: reconnect[id] == 'reconnect' ? 'reconnect' : 'ok', account: installed[id] == true ? account : null),
};
