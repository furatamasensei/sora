// The one way the app talks to the Sorarin server: dio with the session token on every call and a disk cache for
// reads. A GET is always asked of the network first; when that fails the last good copy is returned (marked
// `fromCache`), and `cachedOnly` reads that copy without the network so a page can show data at once.
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';
import 'package:flutter/foundation.dart';

import '../config.dart';
import '../debug_log.dart';
import '../storage/session_store.dart';
import 'pinning_platform.dart';

/// A server reply: `status` 0 means it never arrived (offline, timeout).
class ApiResponse {
  const ApiResponse(this.status, this.data, {this.fromCache = false, this.fromMemory = false, this.unchanged = false});
  final int status;
  final Object? data;
  final bool fromCache;

  /// True when served directly from the in-memory freshness cache (within TTL, zero network I/O).
  final bool fromMemory;

  /// True when a fresh network reply matched the previously cached JSON payload byte-for-byte.
  final bool unchanged;

  bool get ok => status >= 200 && status < 300;

  /// The server's `{"error": …}` (hand-built refusals) or `{"message": …}` (the framework's own), or a fallback
  /// with the status.
  String get error => (data is Map ? ((data as Map)['error'] ?? (data as Map)['message']) as String? : null) ??
      (status == 0 ? 'tidak ada koneksi' : 'server menolak ($status)'); // l10n-ignore: fallback text no screen shows (userError renders refusals)
}

class ApiClient {
  ApiClient({
    required this._sessions,
    required CacheStore cacheStore,
    HttpClientAdapter? adapter,
    String baseUrl = sorarinServer,
    this.freshTtl = const Duration(seconds: 60),
    DateTime Function()? clock,
  }) : _store = _SkipUnchangedCacheStore(cacheStore),
       _baseUrl = baseUrl,
       _clock = clock ?? DateTime.now,
       _dio = Dio(
        BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 20),
          receiveTimeout: const Duration(seconds: 30),
          // the server answers a refusal as JSON (`error` or `message`), never an HTML page
          headers: const {'Accept': 'application/json'},
          // every status comes back as a response; only a missing reply throws
          validateStatus: (_) => true,
        ),
      ) {
    final pinned = adapter ?? pinnedAdapter(baseUrl);
    if (pinned != null) {
      // the deployed server is pinned to its CA family: a proxy's root cannot read the session token
      _dio.httpClientAdapter = pinned;
    }
    _cache = CacheOptions(
      store: _store,
      // the server sends no cache headers: keep every good GET, use it when the network fails
      policy: CachePolicy.refreshForceCache,
      hitCacheOnNetworkFailure: true,
      maxStale: const Duration(days: 30),
    );
    _dio.interceptors.add(DioCacheInterceptor(options: _cache));
    // debug builds only: every call and the answer it got, so the floating log tells the whole story of a page
    if (kDebugMode) {
      _dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (o, h) {
            o.extra['_dbg'] = DateTime.now();
            h.next(o);
          },
          onResponse: (r, h) {
            final ms = DateTime.now().difference((r.requestOptions.extra['_dbg'] as DateTime?) ?? DateTime.now()).inMilliseconds;
            final cached = r.extra[extraFromNetworkKey] == false ? ' (cache)' : '';
            debugLog('api', '${r.requestOptions.method} ${r.requestOptions.path} → ${r.statusCode} ${ms}ms$cached');
            h.next(r);
          },
          onError: (e, h) {
            debugLog('api', '${e.requestOptions.method} ${e.requestOptions.path} ✗ ${e.type.name} ${debugShort(e.error)}');
            h.next(e);
          },
        ),
      );
    }
  }

  final SessionStore _sessions;
  final CacheStore _store;

  /// Called when the server refuses the session (expired, revoked): the app signs in again. Set once at startup.
  void Function()? onUnauthorized;

  /// Called when the server refuses the account for having no active subscription: the subscribe screen.
  void Function()? onUnsubscribed;

  /// Called with the date the quota refills (null when unknown) when the period's AI quota is used up.
  void Function(String? reset)? onQuota;

  /// Called when a Free account used up its day: the day it fills again, and whether it was messages or speech.
  void Function(String? reset, String kind)? onDailyLimit;

  ApiResponse _seen(ApiResponse r) {
    if (r.status == 401) onUnauthorized?.call();
    // decided by `kode`, never the status alone: a provider's own 402 is not the account's (core's net::blocked)
    final d = r.data;
    if (r.status == 402 && d is Map) {
      if (d['kode'] == 'langganan') onUnsubscribed?.call();
      if (d['kode'] == 'kuota') onQuota?.call(d['reset'] as String?);
      if (d['kode'] == 'harian') onDailyLimit?.call(d['reset'] as String?, '${d['jenis'] ?? 'pesan'}');
    }
    return r;
  }
  final String _baseUrl;
  final Duration freshTtl;
  final DateTime Function() _clock;
  final Dio _dio;
  late final CacheOptions _cache;
  static const _maxFresh = 64;
  static const _maxInvalidated = 128;

  final Map<String, ({ApiResponse response, DateTime at})> _fresh = {};
  final Map<String, String> _lastJson = {};
  final Map<String, Future<ApiResponse>> _inFlight = {};
  final Map<String, int> _invalidatedAt = {};
  int _epoch = 0;
  int _seq = 0;

  /// Whether [path] has no fresh in-memory copy (missing or older than [freshTtl]).
  bool isStale(String path) {
    final hit = _fresh[path];
    return hit == null || _clock().difference(hit.at) >= freshTtl;
  }

  static bool _matchesPrefix(String key, String prefix) =>
      key == prefix || key.startsWith('$prefix/') || key.startsWith('$prefix?');

  bool _wasInvalidatedSince(String path, int since) {
    for (final e in _invalidatedAt.entries) {
      if (e.value > since && _matchesPrefix(path, e.key)) return true;
    }
    return false;
  }

  void _recordInvalidated(String prefix) {
    _invalidatedAt.remove(prefix);
    if (_invalidatedAt.length >= _maxInvalidated) {
      _invalidatedAt.remove(_invalidatedAt.keys.first);
    }
    _invalidatedAt[prefix] = ++_seq;
  }

  /// Drops fresh and in-flight entries for [pathPrefix] (exact match, sub-paths, or query-string variants).
  void invalidate(String pathPrefix) {
    final clean = pathPrefix.split('?').first;
    _recordInvalidated(clean);
    _fresh.removeWhere((k, _) => _matchesPrefix(k, clean));
    _lastJson.removeWhere((k, _) => _matchesPrefix(k, clean));
    _inFlight.removeWhere((k, _) => _matchesPrefix(k, clean));
  }

  static String _prefixOf(String path) {
    final clean = path.split('?').first;
    final parts = clean.split('/').where((s) => s.isNotEmpty).toList();
    return parts.isEmpty ? clean : '/${parts.first}';
  }

  Future<Map<String, String>?> _auth() async {
    final t = await _sessions.read();
    return t == null ? null : {'Authorization': 'Bearer $t'};
  }

  /// A signed-in GET, cached. With `cachedOnly`, only the cached copy (status 0 when there is none).
  /// Within [freshTtl], returns the fresh in-memory copy without hitting the network unless `force` is true.
  Future<ApiResponse> get(String path, {bool cachedOnly = false, bool force = false}) async {
    if (cachedOnly) {
      final hit = _fresh.remove(path);
      if (hit != null) {
        _fresh[path] = hit;
        debugLog('api', 'GET $path → ${hit.response.status} (cache-only)');
        return ApiResponse(hit.response.status, hit.response.data, fromCache: true);
      }
      return _cached(path);
    }
    if (!force && !isStale(path)) {
      final hit = _fresh.remove(path)!;
      _fresh[path] = hit;
      debugLog('api', 'GET $path → ${hit.response.status} (fresh)');
      return ApiResponse(hit.response.status, hit.response.data, fromMemory: true);
    }
    if (!force) {
      final pending = _inFlight[path];
      if (pending != null) return pending;
    }
    if (force) _recordInvalidated(path.split('?').first);
    final future = _fetchGet(path, epoch: _epoch, started: ++_seq, force: force);
    if (!force) _inFlight[path] = future;
    try {
      return await future;
    } finally {
      if (!force && identical(_inFlight[path], future)) _inFlight.remove(path);
    }
  }

  Future<ApiResponse> _fetchGet(String path, {required int epoch, required int started, required bool force}) async {
    final auth = await _auth();
    if (auth == null) {
      debugLog('api', 'GET $path → 401 (no session)');
      return const ApiResponse(401, null);
    }
    try {
      final r = await _dio.get<Object?>(path, options: _cache.toOptions().copyWith(headers: auth));
      final fromCache = r.extra[extraFromNetworkKey] == false;
      final res = _seen(ApiResponse(r.statusCode ?? 0, r.data, fromCache: fromCache));
      if (res.ok && !res.fromCache && epoch == _epoch && !_wasInvalidatedSince(path, started)) {
        String? digest;
        try {
          digest = sha256.convert(utf8.encode(jsonEncode(res.data))).toString();
        } catch (_) {}
        final same = digest != null && _lastJson[path] == digest;
        if (digest != null) {
          _lastJson.remove(path);
          if (_lastJson.length >= _maxFresh) {
            _lastJson.remove(_lastJson.keys.first);
          }
          _lastJson[path] = digest;
        }
        final now = _clock();
        _fresh.remove(path);
        if (_fresh.length >= _maxFresh) {
          _fresh.removeWhere((_, v) => now.difference(v.at) >= freshTtl);
          if (_fresh.length >= _maxFresh) {
            _fresh.remove(_fresh.keys.first);
          }
        }
        _fresh[path] = (response: res, at: now);
        if (same && !force) return ApiResponse(res.status, res.data, unchanged: true);
      }
      return res;
    } on DioException catch (e) {
      debugPrint('GET $path gagal: ${e.type} ${e.error}'); // l10n-ignore: log line; a TLS failure otherwise reads as "offline"
      return const ApiResponse(0, null);
    }
  }

  /// A signed-in write (POST, PUT, PATCH, DELETE) with a JSON body; never cached. `receiveTimeout` is for the
  /// routes the server itself lets run longer than 30 s (a Google Calendar sync: 2 minutes); `plain` keeps the reply
  /// as the text it came as (the chat's server-sent events).
  Future<ApiResponse> send(String method, String path, {Object? body, Duration? receiveTimeout, bool plain = false}) async {
    final auth = await _auth();
    if (auth == null) return const ApiResponse(401, null);
    final headers = {
      ...auth,
      'X-Timezone-Offset': '${DateTime.now().timeZoneOffset.inSeconds}',
    };
    final res = _seen(await _request(method, path, body: body, headers: headers, receiveTimeout: receiveTimeout, plain: plain));
    if (res.ok) invalidate(_prefixOf(path));
    return res;
  }

  /// A signed-in multipart upload (`POST`): [fields] plus one `file` part. The speech proxy takes the WAV this way.
  Future<ApiResponse> multipart(String path, {required Map<String, String> fields, required List<int> bytes, required String filename}) async {
    final auth = await _auth();
    if (auth == null) return const ApiResponse(401, null);
    final body = FormData.fromMap({
      ...fields,
      'file': MultipartFile.fromBytes(bytes, filename: filename),
    });
    return _seen(await _request('POST', path, body: body, headers: {...auth, 'X-Timezone-Offset': '${DateTime.now().timeZoneOffset.inSeconds}'}));
  }

  /// A signed-in streaming POST: the status and the reply's lines as they arrive (the speech proxy's server-sent
  /// events). Breaking out of the lines, or [cancel], cancels the response.
  Future<(int, Stream<String>?)> streamLines(String path, {required Object? body, CancelToken? cancel}) async {
    final auth = await _auth();
    if (auth == null) return (401, null);
    final headers = {
      ...auth,
      'X-Timezone-Offset': '${DateTime.now().timeZoneOffset.inSeconds}',
      'Accept': 'application/json',
    };
    try {
      final r = await _dio.post<ResponseBody>(
        path,
        data: body,
        cancelToken: cancel,
        options: Options(responseType: ResponseType.stream, headers: headers, validateStatus: (_) => true),
      );
      final data = r.data;
      if (data == null) return (r.statusCode ?? 0, null);
      return (r.statusCode ?? 0, utf8.decoder.bind(data.stream).transform(const LineSplitter()));
    } on DioException catch (e) {
      debugPrint('POST $path gagal: ${e.type} ${e.error}'); // l10n-ignore: log line
      return (0, null);
    }
  }

  /// A signed-in upload of raw bytes (`POST`), never cached; the name goes URL-encoded in `X-Name`.
  Future<ApiResponse> upload(String path, List<int> bytes, {required String mime, required String name}) async {
    final auth = await _auth();
    if (auth == null) return const ApiResponse(401, null);
    final headers = {...auth, 'content-type': mime, 'x-name': Uri.encodeComponent(name), 'content-length': '${bytes.length}'};
    final res = _seen(await _request('POST', path, body: Stream.value(bytes), headers: headers));
    if (res.ok) invalidate(_prefixOf(path));
    return res;
  }

  /// A signed-in download of raw bytes, never cached: (status, bytes); status 0 = no network.
  Future<(int, Uint8List?)> download(String path) async {
    final auth = await _auth();
    if (auth == null) return (401, null);
    try {
      final r = await _dio.get<List<int>>(
        path,
        options: _cache.copyWith(policy: CachePolicy.noCache).toOptions().copyWith(headers: auth, responseType: ResponseType.bytes),
      );
      _seen(ApiResponse(r.statusCode ?? 0, null));
      final ok = (r.statusCode ?? 0) >= 200 && (r.statusCode ?? 0) < 300;
      return (r.statusCode ?? 0, ok && r.data != null ? Uint8List.fromList(r.data!) : null);
    } on DioException {
      return (0, null);
    }
  }

  /// A call without a session (sign-in, the computer's QR login).
  Future<ApiResponse> public(String method, String path, {Object? body, Map<String, String> headers = const {}}) =>
      _request(method, path, body: body, headers: headers);

  Future<ApiResponse> _request(String method, String path, {Object? body, required Map<String, String> headers, Duration? receiveTimeout, bool plain = false}) async {
    try {
      final r = await _dio.request<Object?>(
        path,
        data: body,
        options: _cache.copyWith(policy: CachePolicy.noCache).toOptions().copyWith(
          method: method,
          headers: headers,
          receiveTimeout: receiveTimeout,
          responseType: plain ? ResponseType.plain : null,
        ),
      );
      return ApiResponse(r.statusCode ?? 0, r.data);
    } on DioException catch (e) {
      debugPrint('$method $path gagal: ${e.type} ${e.error}'); // l10n-ignore: log line; a TLS failure otherwise reads as "offline"
      return const ApiResponse(0, null);
    }
  }

  Future<ApiResponse> _cached(String path) async {
    final key = CacheOptions.defaultCacheKeyBuilder(url: Uri.parse('$_baseUrl$path'));
    final hit = await _store.get(key);
    final content = hit?.content;
    if (hit == null || content == null) {
      debugLog('api', 'GET $path → miss (cache-only)');
      return const ApiResponse(0, null);
    }
    try {
      debugLog('api', 'GET $path → ${hit.statusCode} (cache-only)');
      return ApiResponse(hit.statusCode, jsonDecode(utf8.decode(content)), fromCache: true);
    } catch (_) {
      return const ApiResponse(0, null);
    }
  }

  /// Forgets every cached reply (signing out: the next account must not see this one's data).
  Future<void> clearCache() {
    _epoch++;
    _fresh.clear();
    _lastJson.clear();
    _inFlight.clear();
    _invalidatedAt.clear();
    return _store.clean();
  }
}

/// Skips redundant disk writes (`FileCacheStore` temp write + fsync) when a fresh response has identical bytes to what
/// is already persisted (re-writes after 1 day so offline `maxStale` stays current).
class _SkipUnchangedCacheStore extends CacheStore {
  _SkipUnchangedCacheStore(this._inner);
  final CacheStore _inner;
  final Map<String, ({int status, List<int> content, DateTime at})> _written = {};

  void _remember(String key, ({int status, List<int> content, DateTime at}) entry) {
    if (!_written.containsKey(key) && _written.length >= 64) {
      _written.remove(_written.keys.first);
    }
    _written[key] = entry;
  }

  @override
  Future<bool> exists(String key) => _inner.exists(key);

  @override
  Future<CacheResponse?> get(String key) async {
    final hit = await _inner.get(key);
    if (hit != null && hit.content != null) {
      _remember(key, (status: hit.statusCode, content: hit.content!, at: hit.responseDate));
    }
    return hit;
  }

  @override
  Future<List<CacheResponse>> getFromPath(RegExp pathPattern, {Map<String, String?>? queryParams}) =>
      _inner.getFromPath(pathPattern, queryParams: queryParams);

  @override
  Future<void> set(CacheResponse response) async {
    final prev = _written[response.key];
    final bytes = response.content;
    if (prev != null &&
        bytes != null &&
        prev.status == response.statusCode &&
        listEquals(prev.content, bytes) &&
        response.responseDate.difference(prev.at) < const Duration(days: 1)) {
      return;
    }
    if (bytes != null) {
      _remember(response.key, (status: response.statusCode, content: bytes, at: response.responseDate));
    }
    await _inner.set(response);
  }

  @override
  Future<void> delete(String key, {bool staleOnly = false}) {
    if (!staleOnly) _written.remove(key);
    return _inner.delete(key, staleOnly: staleOnly);
  }

  @override
  Future<void> deleteFromPath(RegExp pathPattern, {Map<String, String?>? queryParams}) {
    _written.clear();
    return _inner.deleteFromPath(pathPattern, queryParams: queryParams);
  }

  @override
  Future<void> clean({CachePriority priorityOrBelow = CachePriority.high, bool staleOnly = false}) {
    if (!staleOnly) _written.clear();
    return _inner.clean(priorityOrBelow: priorityOrBelow, staleOnly: staleOnly);
  }

  @override
  Future<void> close() {
    _written.clear();
    return _inner.close();
  }
}
