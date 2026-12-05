// Native-messaging host for the Sorarin browser extension: the browser starts it and talks over stdin/stdout
// (u32 little-endian length + JSON per message); it relays to the app's WebSocket (browser_bridge.dart) and
// keeps retrying while the app is down. An open native port also keeps the extension's service worker alive,
// which a WebSocket from the extension itself didn't: after 30 s without the app it never reconnected.
// A port of host/src/bin/sorarin-bridge.rs. Build with `dart compile exe app/tool/sorarin_bridge.dart`.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Where the app listens (browserBridgePort in features/desktop/browser_bridge.dart).
const _port = 47392;

Future<void> main() async {
  final queue = <String>[];
  _readNative(queue.add);
  final url = 'ws://127.0.0.1:$_port';
  while (true) {
    final WebSocket ws;
    try {
      ws = await WebSocket.connect(url);
    } on Object {
      await Future<void>.delayed(const Duration(seconds: 1));
      continue;
    }
    final gone = Completer<void>();
    void closed() {
      if (!gone.isCompleted) gone.complete();
    }

    final sub = ws.listen(
      (m) {
        if (m is String) _writeNative(m);
      },
      onDone: closed,
      onError: (Object _) => closed(),
      cancelOnError: true,
    );
    // Send what the extension asked while the app answers (the browser sends one command at a time).
    while (!gone.isCompleted) {
      if (queue.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        continue;
      }
      try {
        ws.add(queue.removeAt(0));
      } on Object {
        break;
      }
    }
    await sub.cancel();
    try {
      await ws.close();
    } on Object {
      // already gone
    }
  }
}

/// The browser closes stdin when the extension disconnects: that ends us.
void _readNative(void Function(String) onMessage) {
  final pending = <int>[];
  stdin.listen((chunk) {
    pending.addAll(chunk);
    while (pending.length >= 4) {
      final len = pending[0] | pending[1] << 8 | pending[2] << 16 | pending[3] << 24;
      if (pending.length < 4 + len) break;
      final message = utf8.decode(pending.sublist(4, 4 + len));
      pending.removeRange(0, 4 + len);
      onMessage(message);
    }
  }, onDone: () => exit(0));
}

void _writeNative(String message) {
  final body = utf8.encode(message);
  final head = ByteData(4)..setUint32(0, body.length, Endian.little);
  stdout.add(head.buffer.asUint8List());
  stdout.add(body);
  unawaited(stdout.flush());
}
