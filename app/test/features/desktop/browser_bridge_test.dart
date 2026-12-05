// Port of host/src/browser.rs tests: a fake extension drives the round trip, a closed browser is waited for.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/desktop/browser_bridge.dart';
import 'package:sora/features/desktop/browser_tools.dart';

void main() {
  test('round trip through a fake extension', () async {
    final bridge = BrowserBridge(port: 0);
    addTearDown(bridge.close);
    await bridge.start();
    final port = bridge.port;
    final sockets = <WebSocket>[];

    Future<void> fake() async {
      final ws = await WebSocket.connect('ws://127.0.0.1:$port');
      sockets.add(ws);
      ws.add('{"ping":1}'); // keepalive noise must be skipped
      ws.listen((m) {
        final v = jsonDecode(m as String) as Map<String, dynamic>;
        final reply = switch (v['cmd']) {
          'snapshot' => {'id': v['id'], 'ok': true, 'result': 'Judul: YouTube'},
          'open' => {'id': v['id'], 'ok': true, 'result': v['url']},
          _ => {'id': v['id'], 'ok': false, 'error': 'elemen 9 tidak ada'},
        };
        ws.add(jsonEncode(reply));
      });
    }

    Future<void> until(bool Function() ok) async {
      while (!ok()) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }

    await fake();
    await until(() => bridge.connected);
    expect(await runBrowserTool(bridge, 'browser_lihat', {}), 'Judul: YouTube');
    await expectLater(
      runBrowserTool(bridge, 'browser_klik', {'nomor': 9}),
      throwsA('elemen 9 tidak ada'),
    );
    expect(await runBrowserTool(bridge, 'browser_buka', {'url': 'https://example.com'}), 'https://example.com');
    expect(await runBrowserTool(bridge, 'cuaca', {}), isNull);

    // Browser closed, then started again: a call waits for the extension to come back instead of failing.
    await sockets.first.close();
    await until(() => !bridge.connected);
    unawaited(Future<void>.delayed(const Duration(milliseconds: 500)).then((_) => fake()));
    expect(await runBrowserTool(bridge, 'browser_lihat', {}), 'Judul: YouTube');
  });
}
