import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sora/core/network/api_client.dart';
import 'package:sora/core/storage/session_store.dart';

/// A session store in memory.
class MemSessions implements SessionStore {
  MemSessions([this.token, this.acc, this.exp]);
  String? token, acc;
  int? exp;
  @override
  Future<String?> read() async => token;
  @override
  Future<String?> account() async => acc;
  @override
  Future<int?> expiresAt() async => exp;
  @override
  Future<void> write(String t, {String? account, int? expiresAt}) async {
    token = t;
    acc = account;
    exp = expiresAt;
  }

  @override
  Future<void> clear() async => token = acc = exp = null;
}

/// Answers like the Sorarin server; `down` makes every request fail like no network.
class FakeServer implements HttpClientAdapter {
  final calls = <String>[];
  final lastHeaders = <String, Map<String, dynamic>>{};
  bool down = false;
  Map<String, Object?> notes = {
    'belanja': ['susu'],
  };

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<List<int>>? body, Future<void>? cancel) async {
    calls.add('${o.method} ${o.path} ${o.headers['Authorization'] ?? '-'}');
    lastHeaders['${o.method} ${o.path}'] = Map<String, dynamic>.from(o.headers);
    if (down) throw DioException.connectionError(requestOptions: o, reason: 'offline');
    if (o.headers['Authorization'] == null) return _json(401, {'error': 'login dulu'});
    if (o.method == 'PUT') {
      final text = await utf8.decodeStream(body!);
      notes = {...notes, ...(jsonDecode(text) as Map).cast<String, Object?>()};
    }
    return _json(200, notes);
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

void main() {
  late FakeServer server;
  late ApiClient api;

  setUp(() {
    server = FakeServer();
    api = ApiClient(sessions: MemSessions('tok'), cacheStore: MemCacheStore(), adapter: server);
  });

  test('every call carries the session; no session is a 401 without a request', () async {
    final r = await api.get('/notes');
    expect(r.status, 200);
    expect(r.data, {'belanja': ['susu']});
    expect(server.calls.single, 'GET /notes Bearer tok');
    final anon = ApiClient(sessions: MemSessions(), cacheStore: MemCacheStore(), adapter: server);
    expect((await anon.get('/notes')).status, 401);
    expect(server.calls, hasLength(1), reason: 'nothing sent without a session');
  });

  test('a GET is cached: offline it returns the last good copy, marked stale', () async {
    await api.get('/notes');
    server.down = true;
    final r = await api.get('/notes');
    expect((r.status, r.fromCache), (200, true));
    expect(r.data, {'belanja': ['susu']});
  });

  test('cachedOnly reads the cache without the network', () async {
    expect((await api.get('/notes', cachedOnly: true)).status, 0, reason: 'nothing cached yet');
    await api.get('/notes');
    server.calls.clear();
    final r = await api.get('/notes', cachedOnly: true);
    expect(r.fromCache, isTrue);
    expect(r.data, {'belanja': ['susu']});
    expect(server.calls, isEmpty);
  });

  test('offline with nothing cached: status 0, no throw', () async {
    server.down = true;
    final r = await api.get('/notes');
    expect((r.status, r.ok), (0, false));
  });

  test('writes send JSON, include X-Timezone-Offset, and are never cached', () async {
    final r = await api.send('PUT', '/notes', body: {'todo': ['a']});
    expect(r.ok, isTrue);
    expect(server.notes['todo'], ['a']);
    expect(
      server.lastHeaders['PUT /notes']?['X-Timezone-Offset'],
      '${DateTime.now().timeZoneOffset.inSeconds}',
    );
    server.down = true;
    expect((await api.send('PUT', '/notes', body: {'x': []})).status, 0);
  });

  test('a refused session (401 from the server) tells the app once per reply', () async {
    var refused = 0;
    final anonServer = ApiClient(sessions: MemSessions('expired'), cacheStore: MemCacheStore(), adapter: _Refuses())
      ..onUnauthorized = () => refused++;
    expect((await anonServer.get('/notes')).status, 401);
    expect((await anonServer.send('PUT', '/notes', body: {})).status, 401);
    expect(refused, 2);
  });

  test('a 402 for the subscription or quota tells the app; a provider 402 does not', () async {
    var locked = 0;
    final quota = <String>[];
    ApiClient on(String body) => ApiClient(sessions: MemSessions('t'), cacheStore: MemCacheStore(), adapter: _Says(402, body))
      ..onUnsubscribed = (() => locked++)
      ..onQuota = quota.add;
    await on('{"error":"langganan tidak aktif","kode":"langganan"}').get('/notes');
    await on('{"error":"kuota habis","kode":"kuota","reset":"2026-12-31"}').send('POST', '/x', body: {});
    await on('{"error":{"message":"Insufficient credits"}}').send('POST', '/x', body: {});
    expect(locked, 1);
    expect(quota, ['Kuota Sora bulan ini sudah habis. Terisi lagi tanggal 31 Desember.']);
  });

  test('every request asks for JSON; the error text is `error`, else `message`', () async {
    await api.get('/notes');
    await api.send('PUT', '/notes', body: {'todo': ['a']});
    expect(server.lastHeaders['GET /notes']?['Accept'], 'application/json');
    expect(server.lastHeaders['PUT /notes']?['Accept'], 'application/json');

    // the framework's own errors (no JSON wanted before) say `message`; hand-built ones still say `error`
    ApiClient says(int status, String body) =>
        ApiClient(sessions: MemSessions('t'), cacheStore: MemCacheStore(), adapter: _Says(status, body));
    expect((await says(422, '{"message":"field model wajib diisi"}').send('POST', '/attachments', body: {})).error, 'field model wajib diisi');
    expect((await says(402, '{"error":"kuota habis","kode":"kuota"}').send('POST', '/x', body: {})).error, 'kuota habis');
    expect((await says(503, '{}').send('POST', '/notes', body: {})).error, 'server menolak (503)');
  });

  test('clearCache forgets the previous account', () async {
    await api.get('/notes');
    await api.clearCache();
    server.down = true;
    expect((await api.get('/notes')).status, 0);
  });
}

class _Refuses implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<List<int>>? body, Future<void>? cancel) async =>
      ResponseBody.fromString('{"error":"login dulu"}', 401, headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      });
  @override
  void close({bool force = false}) {}
}

class _Says implements HttpClientAdapter {
  _Says(this.status, this.body);
  final int status;
  final String body;
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<List<int>>? body, Future<void>? cancel) async =>
      ResponseBody.fromString(this.body, status, headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      });
  @override
  void close({bool force = false}) {}
}
