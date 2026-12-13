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
    expect(await runBrowserTool(bridge, 'browser_view', {}), 'Judul: YouTube');
    await expectLater(
      runBrowserTool(bridge, 'browser_click', {'number': 9}),
      throwsA('elemen 9 tidak ada'),
    );
    expect(await runBrowserTool(bridge, 'browser_open', {'url': 'https://example.com'}), 'https://example.com');
    expect(await runBrowserTool(bridge, 'weather', {}), isNull);

    // Browser closed, then started again: a call waits for the extension to come back instead of failing.
    await sockets.first.close();
    await until(() => !bridge.connected);
    unawaited(Future<void>.delayed(const Duration(milliseconds: 500)).then((_) => fake()));
    expect(await runBrowserTool(bridge, 'browser_view', {}), 'Judul: YouTube');
  });

  test('the browser tools are English for the model (specs/043)', () {
    const indonesian = [' yang ', ' untuk ', ' dengan ', ' jangan ', ' kalau ', ' pengguna ', ' tidak ', ' sudah ', ' belum ', ' hasil '];
    final names = [for (final s in browserToolSpecs) (s['function'] as Map)['name'] as String];
    expect(names, ['browser_view', 'browser_click', 'browser_type', 'browser_scroll', 'browser_back', 'browser_open']);
    for (final spec in browserToolSpecs) {
      final description = (spec['function'] as Map)['description'] as String;
      final lowered = description.toLowerCase();
      for (final word in indonesian) {
        expect(lowered, isNot(contains(word)), reason: '${(spec['function'] as Map)['name']}: $word');
      }
      for (final param in (((spec['function'] as Map)['parameters'] as Map)['properties'] as Map).entries) {
        final text = ((param.value as Map)['description'] as String?)?.toLowerCase() ?? '';
        for (final word in indonesian) {
          expect(text, isNot(contains(word)), reason: '${(spec['function'] as Map)['name']}.${param.key}: $word');
        }
      }
    }
    final scroll = browserToolSpecs[3]['function'] as Map;
    expect(((scroll['parameters'] as Map)['properties'] as Map)['direction']['enum'], ['up', 'down']);
  });
}
