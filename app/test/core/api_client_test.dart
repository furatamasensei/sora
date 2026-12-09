import 'dart:async';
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
    final r = await api.get('/notes', force: true);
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
    final quota = <String?>[];
    ApiClient on(String body) => ApiClient(sessions: MemSessions('t'), cacheStore: MemCacheStore(), adapter: _Says(402, body))
      ..onUnsubscribed = (() => locked++)
      ..onQuota = quota.add;
    await on('{"error":"langganan tidak aktif","kode":"langganan"}').get('/notes');
    await on('{"error":"kuota habis","kode":"kuota","reset":"2026-12-31"}').send('POST', '/x', body: {});
    await on('{"error":{"message":"Insufficient credits"}}').send('POST', '/x', body: {});
    expect(locked, 1);
    expect(quota, ['2026-12-31']);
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

  test('fresh GET returns cached copy within TTL without hitting network, then refreshes after TTL', () async {
    var now = DateTime(2026, 12, 8, 12, 0, 0);
    final timed = ApiClient(
      sessions: MemSessions('tok'),
      cacheStore: MemCacheStore(),
      adapter: server,
      freshTtl: const Duration(seconds: 60),
      clock: () => now,
    );
    expect(timed.isStale('/notes'), isTrue);
    final r1 = await timed.get('/notes');
    expect((r1.status, r1.fromCache, r1.fromMemory), (200, false, false));
    expect(server.calls, hasLength(1));
    expect(timed.isStale('/notes'), isFalse);

    now = now.add(const Duration(seconds: 30));
    final r2 = await timed.get('/notes');
    expect((r2.status, r2.fromCache, r2.fromMemory), (200, false, true));
    expect(r2.data, {'belanja': ['susu']});
    expect(server.calls, hasLength(1), reason: 'within 60s TTL must not hit network');

    now = now.add(const Duration(seconds: 31));
    expect(timed.isStale('/notes'), isTrue);
    final r3 = await timed.get('/notes');
    expect(r3.status, 200);
    expect(server.calls, hasLength(2), reason: 'expired TTL hits network');
  });

  test('force: true bypasses fresh cache and hits network', () async {
    var now = DateTime(2026, 12, 8, 12, 0, 0);
    final timed = ApiClient(
      sessions: MemSessions('tok'),
      cacheStore: MemCacheStore(),
      adapter: server,
      clock: () => now,
    );
    await timed.get('/notes');
    expect(server.calls, hasLength(1));
    now = now.add(const Duration(seconds: 5));
    await timed.get('/notes', force: true);
    expect(server.calls, hasLength(2));
  });

  test('concurrent GETs for the same path share one in-flight request', () async {
    final started = Completer<void>();
    final gate = Completer<void>();
    var calls = 0;
    final slow = _DelayedServer(() {
      calls++;
      if (!started.isCompleted) started.complete();
      return gate.future;
    });
    final client = ApiClient(sessions: MemSessions('tok'), cacheStore: MemCacheStore(), adapter: slow);
    final f1 = client.get('/notes');
    final f2 = client.get('/notes');
    await started.future;
    expect(calls, 1);
    gate.complete();
    final results = await Future.wait([f1, f2]);
    expect(results[0].status, 200);
    expect(results[1].status, 200);
    expect(calls, 1);
  });

  test('failed or offline-fallback GET does not stamp path fresh', () async {
    var now = DateTime(2026, 12, 8, 12, 0, 0);
    final failing = ApiClient(
      sessions: MemSessions('tok'),
      cacheStore: MemCacheStore(),
      adapter: _Says(500, '{"error":"boom"}'),
      clock: () => now,
    );
    expect((await failing.get('/notes')).status, 500);
    expect(failing.isStale('/notes'), isTrue);

    final timed = ApiClient(
      sessions: MemSessions('tok'),
      cacheStore: MemCacheStore(),
      adapter: server,
      clock: () => now,
    );
    await timed.get('/notes');
    now = now.add(const Duration(seconds: 61));
    server.down = true;
    final fallback = await timed.get('/notes');
    expect((fallback.status, fallback.fromCache), (200, true));
    expect(timed.isStale('/notes'), isTrue, reason: 'disk fallback must stay stale so recovery retries');
  });

  test('writes auto-invalidate matching path prefix including query-string keys, and invalidate() clears cross-prefix paths', () async {
    var now = DateTime(2026, 12, 8, 12, 0, 0);
    final timed = ApiClient(
      sessions: MemSessions('tok'),
      cacheStore: MemCacheStore(),
      adapter: server,
      clock: () => now,
    );
    await timed.get('/library?limit=30');
    await timed.get('/library?kind=presentation&limit=30');
    await timed.get('/prefs');
    expect(timed.isStale('/library?limit=30'), isFalse);
    expect(timed.isStale('/library?kind=presentation&limit=30'), isFalse);
    expect(timed.isStale('/prefs'), isFalse);

    await timed.send('POST', '/library/abc', body: {});
    expect(timed.isStale('/library?limit=30'), isTrue);
    expect(timed.isStale('/library?kind=presentation&limit=30'), isTrue);
    expect(timed.isStale('/prefs'), isFalse);

    timed.invalidate('/prefs');
    expect(timed.isStale('/prefs'), isTrue);
  });

  test('clearCache while a GET is in-flight prevents the old response from poisoning _fresh', () async {
    final started = Completer<void>();
    final gate = Completer<void>();
    final slow = _DelayedServer(() {
      if (!started.isCompleted) started.complete();
      return gate.future;
    });
    final client = ApiClient(sessions: MemSessions('tok'), cacheStore: MemCacheStore(), adapter: slow);
    final inflight = client.get('/notes');
    await started.future;
    await client.clearCache();
    gate.complete();
    await inflight;
    expect(client.isStale('/notes'), isTrue, reason: 'pre-signout in-flight response must not populate _fresh');
  });

  test('invalidate while a GET is in-flight drops dedup and prevents stale response from stamping _fresh', () async {
    final started = Completer<void>();
    final gate = Completer<void>();
    var calls = 0;
    final slow = _DelayedServer(() {
      calls++;
      if (!started.isCompleted) started.complete();
      return calls == 1 ? gate.future : Future<void>.value();
    });
    final client = ApiClient(sessions: MemSessions('tok'), cacheStore: MemCacheStore(), adapter: slow);
    final oldGet = client.get('/notes');
    await started.future;
    expect(calls, 1);

    client.invalidate('/notes');
    // a new GET after invalidation must start a fresh network request rather than joining the pre-write in-flight one
    final freshGet = await client.get('/notes');
    expect(freshGet.status, 200);
    expect(calls, 2);

    // when the pre-write GET finishes later, it must not overwrite _fresh or mark it stale
    gate.complete();
    await oldGet;
    expect(client.isStale('/notes'), isFalse);
  });

  test('stale GET marks unchanged when JSON matches, clears after invalidate or data change, and skips disk rewrite', () async {
    var now = DateTime(2026, 12, 8, 12, 0, 0);
    final store = _CountingCacheStore();
    final timed = ApiClient(
      sessions: MemSessions('tok'),
      cacheStore: store,
      adapter: server,
      freshTtl: const Duration(seconds: 60),
      clock: () => now,
    );
    final r1 = await timed.get('/notes');
    expect((r1.ok, r1.unchanged), (true, false));
    expect(store.setCalls, 1);

    // after TTL with identical server payload: unchanged is true and disk store is not rewritten
    now = now.add(const Duration(seconds: 61));
    final r2 = await timed.get('/notes');
    expect((r2.ok, r2.unchanged, r2.fromMemory), (true, true, false));
    expect(store.setCalls, 1, reason: 'identical bytes must skip redundant disk cache writes');

    // after TTL with modified server payload: unchanged is false and disk store updates
    server.notes = {'belanja': ['susu', 'roti']};
    now = now.add(const Duration(seconds: 61));
    final r3 = await timed.get('/notes');
    expect((r3.ok, r3.unchanged), (true, false));
    expect(store.setCalls, 2);

    // after invalidate: even identical payload must not report unchanged
    timed.invalidate('/notes');
    final r4 = await timed.get('/notes');
    expect((r4.ok, r4.unchanged), (true, false));

    // force: true must also never report unchanged so explicit refreshes notify listeners
    final r5 = await timed.get('/notes', force: true);
    expect((r5.ok, r5.unchanged), (true, false));
  });

  test('evicts oldest _fresh and _lastJson entries beyond 64-entry LRU cap', () async {
    final api = ApiClient(sessions: MemSessions('tok'), cacheStore: MemCacheStore(), adapter: _Says(200, '{"ok":true}'));
    for (var i = 0; i < 65; i++) {
      await api.get('/item/$i');
    }
    expect(api.isStale('/item/0'), isTrue);
    expect(api.isStale('/item/64'), isFalse);
    final refetch0 = await api.get('/item/0');
    expect(refetch0.unchanged, isFalse);
  });
}

class _DelayedServer implements HttpClientAdapter {
  _DelayedServer(this._wait);
  final Future<void> Function() _wait;

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<List<int>>? body, Future<void>? cancel) async {
    await _wait();
    return ResponseBody.fromString('{"ok":true}', 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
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

class _CountingCacheStore extends MemCacheStore {
  int setCalls = 0;

  @override
  Future<void> set(CacheResponse response) {
    setCalls++;
    return super.set(response);
  }
}
