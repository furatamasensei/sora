// Debug builds only: wraps dart:io's HttpClient via HttpOverrides so every outgoing HTTP request in the app
// (Dio, pinned API calls, Google OAuth, images, plugins) is logged with method, redacted URL, status, duration,
// and byte length. Silent and unmounted in release builds.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kDebugMode;

import '../debug_log.dart';

const _sensitiveParams = {
  'access_token',
  'refresh_token',
  'id_token',
  'token',
  'key',
  'api_key',
  'apikey',
  'code',
  'secret',
  'client_secret',
  'password',
  'sig',
  'signature',
};

/// Installs global [HttpOverrides] logging in debug builds; preserves any existing overrides and TLS [SecurityContext].
void installDebugHttpLogging() {
  if (!kDebugMode) return;
  final current = HttpOverrides.current;
  if (current is _DebugHttpOverrides) return;
  HttpOverrides.global = _DebugHttpOverrides(current);
}

/// Formats [uri] for debug logs with sensitive query parameter values redacted.
String redactDebugUri(Uri uri) {
  if (!uri.hasQuery) return uri.toString();
  final redacted = <String, List<String>>{};
  var changed = false;
  for (final entry in uri.queryParametersAll.entries) {
    if (_sensitiveParams.contains(entry.key.toLowerCase())) {
      redacted[entry.key] = const ['***'];
      changed = true;
    } else {
      redacted[entry.key] = entry.value;
    }
  }
  if (!changed) return uri.toString();
  return uri.replace(queryParameters: redacted).toString();
}

String _redactRaw(String host, int port, String path) {
  final parsed = Uri.tryParse('http://$host:$port$path');
  if (parsed == null) return '$host:$port$path';
  final full = redactDebugUri(parsed);
  return full.startsWith('http://') ? full.substring('http://'.length) : full;
}

class _DebugHttpOverrides extends HttpOverrides {
  _DebugHttpOverrides(this._previous);

  final HttpOverrides? _previous;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final inner = _previous?.createHttpClient(context) ?? super.createHttpClient(context);
    return _LoggingHttpClient(inner);
  }

  @override
  String findProxyFromEnvironment(Uri url, Map<String, String>? environment) {
    return _previous?.findProxyFromEnvironment(url, environment) ?? super.findProxyFromEnvironment(url, environment);
  }
}

class _LoggingHttpClient implements HttpClient {
  _LoggingHttpClient(this._inner);

  final HttpClient _inner;

  Future<HttpClientRequest> _wrap(String method, String url, Future<HttpClientRequest> Function() run) async {
    final sw = Stopwatch()..start();
    debugLog('net', '→ $method $url');
    try {
      final req = await run();
      return _LoggingHttpClientRequest(req, method: method, url: url, sw: sw);
    } catch (e) {
      debugLog('net', '✗ $method $url ${sw.elapsedMilliseconds}ms ${debugShort(e)}');
      rethrow;
    }
  }

  @override
  Future<HttpClientRequest> open(String method, String host, int port, String path) =>
      _wrap(method.toUpperCase(), _redactRaw(host, port, path), () => _inner.open(method, host, port, path));

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) =>
      _wrap(method.toUpperCase(), redactDebugUri(url), () => _inner.openUrl(method, url));

  @override
  Future<HttpClientRequest> get(String host, int port, String path) => open('GET', host, port, path);

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);

  @override
  Future<HttpClientRequest> post(String host, int port, String path) => open('POST', host, port, path);

  @override
  Future<HttpClientRequest> postUrl(Uri url) => openUrl('POST', url);

  @override
  Future<HttpClientRequest> put(String host, int port, String path) => open('PUT', host, port, path);

  @override
  Future<HttpClientRequest> putUrl(Uri url) => openUrl('PUT', url);

  @override
  Future<HttpClientRequest> delete(String host, int port, String path) => open('DELETE', host, port, path);

  @override
  Future<HttpClientRequest> deleteUrl(Uri url) => openUrl('DELETE', url);

  @override
  Future<HttpClientRequest> patch(String host, int port, String path) => open('PATCH', host, port, path);

  @override
  Future<HttpClientRequest> patchUrl(Uri url) => openUrl('PATCH', url);

  @override
  Future<HttpClientRequest> head(String host, int port, String path) => open('HEAD', host, port, path);

  @override
  Future<HttpClientRequest> headUrl(Uri url) => openUrl('HEAD', url);

  @override
  bool get autoUncompress => _inner.autoUncompress;
  @override
  set autoUncompress(bool value) => _inner.autoUncompress = value;

  @override
  Duration? get connectionTimeout => _inner.connectionTimeout;
  @override
  set connectionTimeout(Duration? value) => _inner.connectionTimeout = value;

  @override
  Duration get idleTimeout => _inner.idleTimeout;
  @override
  set idleTimeout(Duration value) => _inner.idleTimeout = value;

  @override
  int? get maxConnectionsPerHost => _inner.maxConnectionsPerHost;
  @override
  set maxConnectionsPerHost(int? value) => _inner.maxConnectionsPerHost = value;

  @override
  String? get userAgent => _inner.userAgent;
  @override
  set userAgent(String? value) => _inner.userAgent = value;

  @override
  set authenticate(Future<bool> Function(Uri url, String scheme, String? realm)? f) => _inner.authenticate = f;

  @override
  set authenticateProxy(Future<bool> Function(String host, int port, String scheme, String? realm)? f) =>
      _inner.authenticateProxy = f;

  @override
  set badCertificateCallback(bool Function(X509Certificate cert, String host, int port)? callback) =>
      _inner.badCertificateCallback = callback;

  @override
  set connectionFactory(Future<ConnectionTask<Socket>> Function(Uri url, String? proxyHost, int? proxyPort)? f) =>
      _inner.connectionFactory = f;

  @override
  set findProxy(String Function(Uri url)? f) => _inner.findProxy = f;

  @override
  set keyLog(Function(String line)? callback) => _inner.keyLog = callback;

  @override
  void addCredentials(Uri url, String realm, HttpClientCredentials credentials) =>
      _inner.addCredentials(url, realm, credentials);

  @override
  void addProxyCredentials(String host, int port, String realm, HttpClientCredentials credentials) =>
      _inner.addProxyCredentials(host, port, realm, credentials);

  @override
  void close({bool force = false}) => _inner.close(force: force);
}

class _LoggingHttpClientRequest implements HttpClientRequest {
  _LoggingHttpClientRequest(this._inner, {required this.method, required this.url, required this.sw});

  final HttpClientRequest _inner;
  @override
  final String method;
  final String url;
  final Stopwatch sw;
  bool _logged = false;

  void _logResponse(HttpClientResponse res) {
    if (_logged) return;
    _logged = true;
    final len = res.contentLength >= 0 ? ' ${res.contentLength}B' : '';
    debugLog('net', '← $method $url ${res.statusCode} ${sw.elapsedMilliseconds}ms$len');
  }

  void _logError(Object e) {
    if (_logged) return;
    _logged = true;
    debugLog('net', '✗ $method $url ${sw.elapsedMilliseconds}ms ${debugShort(e)}');
  }

  @override
  Future<HttpClientResponse> close() async {
    try {
      final res = await _inner.close();
      _logResponse(res);
      return res;
    } catch (e) {
      _logError(e);
      rethrow;
    }
  }

  @override
  Future<HttpClientResponse> get done => _inner.done.then(
    (res) {
      _logResponse(res);
      return res;
    },
    onError: (Object e, StackTrace st) {
      _logError(e);
      Error.throwWithStackTrace(e, st);
    },
  );

  @override
  void abort([Object? exception, StackTrace? stackTrace]) {
    _logError(exception ?? 'aborted');
    _inner.abort(exception, stackTrace);
  }

  @override
  bool get bufferOutput => _inner.bufferOutput;
  @override
  set bufferOutput(bool value) => _inner.bufferOutput = value;

  @override
  int get contentLength => _inner.contentLength;
  @override
  set contentLength(int value) => _inner.contentLength = value;

  @override
  Encoding get encoding => _inner.encoding;
  @override
  set encoding(Encoding value) => _inner.encoding = value;

  @override
  bool get followRedirects => _inner.followRedirects;
  @override
  set followRedirects(bool value) => _inner.followRedirects = value;

  @override
  int get maxRedirects => _inner.maxRedirects;
  @override
  set maxRedirects(int value) => _inner.maxRedirects = value;

  @override
  bool get persistentConnection => _inner.persistentConnection;
  @override
  set persistentConnection(bool value) => _inner.persistentConnection = value;

  @override
  HttpConnectionInfo? get connectionInfo => _inner.connectionInfo;

  @override
  List<Cookie> get cookies => _inner.cookies;

  @override
  HttpHeaders get headers => _inner.headers;

  @override
  Uri get uri => _inner.uri;

  @override
  void add(List<int> data) => _inner.add(data);

  @override
  void addError(Object error, [StackTrace? stackTrace]) => _inner.addError(error, stackTrace);

  @override
  Future<dynamic> addStream(Stream<List<int>> stream) => _inner.addStream(stream);

  @override
  Future<dynamic> flush() => _inner.flush();

  @override
  void write(Object? object) => _inner.write(object);

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) => _inner.writeAll(objects, separator);

  @override
  void writeCharCode(int charCode) => _inner.writeCharCode(charCode);

  @override
  void writeln([Object? object = '']) => _inner.writeln(object);
}
