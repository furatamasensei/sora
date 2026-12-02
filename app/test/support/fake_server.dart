import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';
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

/// A server answering with `handle(method, path, jsonBody)` → (status, body); a throw is no network.
class ScriptedServer implements HttpClientAdapter {
  ScriptedServer(this.handle);
  (int, Object?) Function(String method, String path, Object? body) handle;

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<List<int>>? body, Future<void>? cancel) async {
    final text = body == null ? '' : await utf8.decodeStream(body);
    final (int, Object?) r;
    try {
      r = handle(o.method, o.path, text.isEmpty ? null : jsonDecode(text));
    } catch (_) {
      throw DioException.connectionError(requestOptions: o, reason: 'offline');
    }
    return ResponseBody.fromString(jsonEncode(r.$2), r.$1, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

ApiClient apiOn(ScriptedServer server, {String? token = 'tok'}) =>
    ApiClient(sessions: MemSessions(token), cacheStore: MemCacheStore(), adapter: server);
