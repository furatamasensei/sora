// Sora driving the user's own browser through the Sorarin extension: this app runs a local WebSocket
// server, the extension connects to it and runs each command in the active tab of the user's normal,
// logged-in profile. One request at a time: `{id, cmd, ...}` -> `{id, ok, result|error}`. A port of
// host/src/browser.rs; the native-messaging relay that carries the extension's side is tool/sorarin_bridge.dart.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Where the extension connects (it retries every few seconds while the app is down).
const int browserBridgePort = 47392;

/// How long a call waits for the extension after the browser was closed (Brave + bridge take a few seconds).
const Duration _reconnectWait = Duration(seconds: 15);
const Duration _callWait = Duration(seconds: 25);

class BrowserBridge {
  BrowserBridge({int? port}) : _port = port ?? browserBridgePort;

  final int _port;
  HttpServer? _server;
  Future<void>? _starting;

  /// The extension's current connection; a new connection replaces it.
  WebSocket? _ws;
  StreamController<Object?>? _inbox;
  var _connections = 0;
  var _seq = 0;

  /// One call at a time: the extension handles one command at a time, and both directions of the socket
  /// are read by whichever call is running.
  Future<void> _queue = Future<void>.value();

  /// The bound port (tests pass 0 and read the real one).
  int get port => _server?.port ?? _port;

  /// Whether the extension is connected.
  bool get connected => _ws != null;

  /// Bumped on every extension connection, so a caller can wait for a fresh one.
  int get connections => _connections;

  /// Starts the server once.
  Future<void> start() => _starting ??= _bind();

  Future<void> _bind() async {
    try {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, _port);
      _server = server;
      server.listen(_accept);
    } on SocketException {
      stderr.writeln('browser: port $_port sudah dipakai');
    }
  }

  Future<void> close() async {
    final server = _server, ws = _ws;
    _server = null;
    _starting = null;
    _ws = null;
    _inbox = null;
    await ws?.close();
    await server?.close(force: true);
  }

  void _accept(HttpRequest req) {
    // Only the extension (or the relay, which sends no Origin) may drive the user's browser.
    final origin = req.headers.value('origin');
    if (origin != null && !_originAllowed(origin)) {
      req.response.statusCode = HttpStatus.forbidden;
      unawaited(req.response.close());
      return;
    }
    if (!WebSocketTransformer.isUpgradeRequest(req)) {
      req.response.statusCode = HttpStatus.notFound;
      unawaited(req.response.close());
      return;
    }
    unawaited(_upgrade(req));
  }

  static bool _originAllowed(String origin) =>
      origin.startsWith('chrome-extension://') ||
      origin.startsWith('moz-extension://') ||
      origin.startsWith('safari-web-extension://');

  Future<void> _upgrade(HttpRequest req) async {
    final WebSocket ws;
    try {
      ws = await WebSocketTransformer.upgrade(req);
    } on Object {
      return;
    }
    final old = _ws;
    final inbox = StreamController<Object?>.broadcast();
    _ws = ws;
    _inbox = inbox;
    _connections += 1;
    if (old != null) unawaited(old.close());
    void gone() {
      if (identical(_ws, ws)) {
        _ws = null;
        _inbox = null;
      }
      unawaited(inbox.close());
    }

    ws.listen(inbox.add, onDone: gone, onError: (Object _) => gone());
  }

  /// Waits up to [d] for an extension connection newer than [since] (a [connections] value).
  Future<bool> waitReconnect(int since, Duration d) async {
    final end = DateTime.now().add(d);
    while (connections == since) {
      if (DateTime.now().isAfter(end)) return false;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return true;
  }

  /// Runs one command in the user's browser; if the extension is gone (browser closed, just being started
  /// again), waits for it to reconnect and tries once more.
  Future<Object?> call(Map<String, dynamic> cmd) => _queued(() async {
    final since = connections;
    try {
      return await _send(cmd);
    } on Object catch (e) {
      final reason = '$e';
      if (reason.contains('terputus') || reason.contains('belum terpasang')) {
        if (await waitReconnect(since, _reconnectWait)) return _send(cmd);
      }
      rethrow;
    }
  });

  /// Opens [url] in the user's browser through the extension (a new tab).
  /// No waiting: when the browser is closed the caller launches it with the URL instead.
  Future<void> open(String url) => _queued(
    () => _send({'cmd': 'open', 'url': url}),
  ).then<void>((_) {});

  Future<Object?> _queued(Future<Object?> Function() job) {
    final done = _queue.then((_) => job());
    _queue = done.then<void>((_) {}, onError: (Object _) {});
    return done;
  }

  Future<Object?> _send(Map<String, dynamic> cmd) async {
    final ws = _ws, inbox = _inbox;
    if (ws == null || inbox == null) {
      throw 'ekstensi Sorarin belum terpasang di browser'; // l10n-ignore: tool result read by the model
    }
    final id = ++_seq;
    try {
      ws.add(jsonEncode({...cmd, 'id': id}));
    } on Object {
      _drop(ws);
      throw 'ekstensi browser terputus'; // l10n-ignore: tool result read by the model
    }
    final Object? raw;
    try {
      raw = await inbox.stream.firstWhere((m) => _isAnswer(m, id)).timeout(_callWait);
    } on TimeoutException {
      // The extension is still there, it just did not answer: not a disconnect, so no retry.
      throw 'browser tidak menjawab'; // l10n-ignore: tool result read by the model
    } on StateError {
      _drop(ws);
      throw 'ekstensi browser terputus'; // l10n-ignore: tool result read by the model
    }
    final v = jsonDecode(raw as String) as Map<String, dynamic>;
    if (v['ok'] == true) return v['result'];
    throw (v['error'] as String?) ?? 'perintah browser gagal'; // l10n-ignore: tool result read by the model
  }

  /// The extension also sends keepalive pings and (rarely) a stale answer: only ours counts.
  static bool _isAnswer(Object? message, int id) {
    if (message is! String) return false;
    try {
      return (jsonDecode(message) as Map)['id'] == id;
    } on Object {
      return false;
    }
  }

  void _drop(WebSocket ws) {
    if (!identical(_ws, ws)) return;
    _ws = null;
    _inbox = null;
    unawaited(ws.close());
  }
}
