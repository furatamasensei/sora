import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sora/core/network/api_client.dart';
import 'package:sora/features/integrations/bloc/connectors_cubit.dart';
import 'package:sora/features/integrations/data/connectors_repository.dart';

import 'fake_marketplace.dart';
import 'fakes.dart';

/// The connectors routes of the contract over [rows]; [refusal] answers every call instead, and [connect]/[add] are
/// what the two writes answer.
class _Server implements HttpClientAdapter {
  Map<String, Object?> rows = {'connectors': <Object?>[]};
  Map<String, Object?> connect = {'authorize_url': 'https://auth.example/notion'};
  Map<String, Object?> add = {};
  Map<String, Object?>? refusal;
  int refusalStatus = 422;
  final calls = <String>[];

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<List<int>>? body, Future<void>? cancel) async {
    calls.add('${o.method} ${o.path}');
    if (refusal != null) return _json(refusalStatus, refusal!);
    if (o.path == '/connectors' && o.method == 'GET') return _json(200, rows);
    if (o.path == '/connectors/custom' && o.method == 'POST') return _json(200, add);
    final m = RegExp(r'^/connectors/([^/]+)(/connect)?$').firstMatch(o.path);
    final id = m?.group(1);
    if (id != null && m!.group(2) != null) return _json(200, connect);
    final row = (rows['connectors'] as List).whereType<Map<String, Object?>>().where((c) => c['id'] == id).firstOrNull;
    if (row != null && o.method == 'GET') return _json(200, row);
    if (row != null && o.method == 'DELETE') return _json(204, const {});
    return _json(404, {'error': 'not_found'});
  }

  ResponseBody _json(int status, Object body) => ResponseBody.fromString(
    body is Map ? _encode(body) : '',
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  static String _encode(Object body) => jsonEncode(body);

  @override
  void close({bool force = false}) {}
}

Map<String, Object?> row(
  String id, {
  String group = 'productivity',
  bool custom = false,
  String? url,
  String state = 'available',
  String? account,
  int tools = 0,
  int? connectedAt,
  List<Map<String, Object?>> actions = const [],
}) => {
  'id': id,
  'name': id,
  'group': group,
  'icon': id,
  'custom': custom,
  'url': url,
  'state': state,
  'account': account,
  'tools': tools,
  'connected_at': connectedAt,
  'actions': actions,
};

void main() {
  group('ConnectorsRepository', () {
    ConnectorsRepository repo(_Server server) =>
        ConnectorsRepository(ApiClient(sessions: MemSessions(), cacheStore: MemCacheStore(), adapter: server));

    test('list parses every field of the contract item', () async {
      final server = _Server()
        ..rows = {
          'connectors': [
            row('notion', state: 'connected', account: "Donny's workspace", tools: 7, connectedAt: 1733100000),
            row('custom_ab12', group: 'custom', custom: true, url: 'https://mcp.example/mcp'),
          ],
        };
      final items = await repo(server).list();
      expect(items.map((c) => c.id), ['notion', 'custom_ab12']);
      expect(items.first.state, ConnectorState.connected);
      expect(items.first.account, "Donny's workspace");
      expect(items.first.tools, 7);
      expect(items.first.connectedAt, DateTime.fromMillisecondsSinceEpoch(1733100000000));
      expect(items.last.custom, isTrue);
      expect(items.last.url, 'https://mcp.example/mcp');
      expect(items.last.state, ConnectorState.available);
    });

    test('detail parses the actions and whether each one is read only', () async {
      final server = _Server()
        ..rows = {
          'connectors': [
            row(
              'notion',
              state: 'connected',
              actions: [
                {'name': 'search', 'title': 'Search pages', 'description': 'Find pages', 'read_only': true},
                {'name': 'create', 'description': 'Write a page', 'read_only': false},
              ],
            ),
          ],
        };
      final detail = await repo(server).detail('notion');
      expect(detail.connector.id, 'notion');
      expect(detail.actions.map((a) => a.name), ['search', 'create']);
      expect(detail.actions.first.readOnly, isTrue);
      expect(detail.actions.last.readOnly, isFalse);
    });

    test('connect tells the browser page from an already connected server', () async {
      final server = _Server();
      expect(
        await repo(server).connect('notion'),
        isA<ConnectAuthorize>().having((r) => r.url, 'url', 'https://auth.example/notion'),
      );
      server.connect = {'connected': true};
      expect(await repo(server).connect('notion'), isA<ConnectDone>());
    });

    test('a refusal carries the contract code, never the status', () async {
      final server = _Server()
        ..refusal = {'error': 'private_address'}
        ..refusalStatus = 422;
      await expectLater(
        repo(server).addCustom('https://10.0.0.1/mcp'),
        throwsA(isA<ConnectorsException>().having((e) => e.code, 'code', 'private_address')),
      );
    });
  });

  group('ConnectorsCubit', () {
    ConnectorsCubit cubit(
      FakeConnectorsSource source, {
      List<Uri>? opened,
      Duration pollFor = const Duration(milliseconds: 200),
    }) {
      final c = ConnectorsCubit(
        source,
        pollEvery: const Duration(milliseconds: 5),
        pollFor: pollFor,
        open: (url) async {
          opened?.add(url);
          return true;
        },
      );
      addTearDown(c.close);
      return c;
    }

    test('load shows the list and stops loading', () async {
      final source = FakeConnectorsSource()..items = [connector('notion')];
      final c = cubit(source);
      expect(c.state.loading, isTrue);
      await c.load();
      expect(c.state.loading, isFalse);
      expect(c.state.items.single.id, 'notion');
    });

    test('a failed load keeps what is shown and carries the code', () async {
      final source = FakeConnectorsSource()..items = [connector('notion')];
      final c = cubit(source);
      await c.load();
      source.listError = 'unreachable';
      await c.load();
      expect(c.state.error, 'unreachable');
      expect(c.state.items.single.id, 'notion');
    });

    test('connect opens the authorize page and polls until the server reports it connected', () async {
      final opened = <Uri>[];
      final source = FakeConnectorsSource()
        ..items = [connector('notion')]
        ..connectResult = const ConnectAuthorize('https://auth.example/notion')
        ..script.addAll([
          [connector('notion')],
          [connector('notion', state: ConnectorState.connected, tools: 7)],
        ]);
      final c = cubit(source, opened: opened);
      await c.connect('notion');
      expect(opened.single.toString(), 'https://auth.example/notion');
      expect(source.listCalls, 2, reason: 'one poll said available, the next said connected');
      expect(c.state.pendingId, isNull);
      expect(c.state.item('notion')!.state, ConnectorState.connected);
      expect(c.state.item('notion')!.tools, 7);
    });

    test('a reconnect keeps polling while the owner signs in, then clears pending', () async {
      final source = FakeConnectorsSource()
        ..items = [connector('notion', state: ConnectorState.reconnect)]
        ..connectResult = const ConnectAuthorize('https://auth.example/notion')
        ..script.addAll([
          [connector('notion', state: ConnectorState.reconnect)],
          [connector('notion', state: ConnectorState.reconnect)],
          [connector('notion', state: ConnectorState.connected)],
        ]);
      final c = ConnectorsCubit(
        source,
        pollEvery: const Duration(milliseconds: 20),
        pollFor: const Duration(seconds: 2),
        open: (_) async => true,
      );
      addTearDown(c.close);
      final done = c.connect('notion');
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(c.state.pendingId, 'notion', reason: 'still waiting after a poll that only said reconnect');
      expect(c.state.item('notion')!.state, ConnectorState.reconnect);
      await done;
      expect(source.listCalls, 3, reason: 'two polls said reconnect, the third said connected');
      expect(c.state.pendingId, isNull);
      expect(c.state.item('notion')!.state, ConnectorState.connected);
    });

    test('a connect that never lands stops at the deadline with nothing pending', () async {
      final source = FakeConnectorsSource()
        ..items = [connector('notion')]
        ..connectResult = const ConnectAuthorize('https://auth.example/notion');
      final c = cubit(source, pollFor: const Duration(milliseconds: 30));
      await c.connect('notion');
      expect(c.state.pendingId, isNull);
      expect(source.listCalls, greaterThan(1));
      expect(c.state.item('notion')!.state, ConnectorState.available);
    });

    test('returning from the browser without signing in stops the spinner at once', () async {
      final source = FakeConnectorsSource()
        ..items = [connector('stripe')]
        ..connectResult = const ConnectAuthorize('https://auth.example/stripe');
      final c = ConnectorsCubit(
        source,
        pollEvery: const Duration(milliseconds: 2000),
        pollFor: const Duration(minutes: 2),
        open: (_) async => true,
      );
      addTearDown(c.close);
      final done = c.connect('stripe');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(c.state.pendingId, 'stripe');
      c.resumed();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(c.state.pendingId, isNull);
      expect(c.state.item('stripe')!.state, ConnectorState.available);
      expect(source.listCalls, 1, reason: 'one check on return, no further polling');
      await done;
    });

    test('returning from the browser after approving shows it connected at once', () async {
      final source = FakeConnectorsSource()
        ..items = [connector('stripe')]
        ..connectResult = const ConnectAuthorize('https://auth.example/stripe')
        ..script.addAll([
          [connector('stripe', state: ConnectorState.connected, tools: 9)],
        ]);
      final c = ConnectorsCubit(
        source,
        pollEvery: const Duration(milliseconds: 2000),
        pollFor: const Duration(minutes: 2),
        open: (_) async => true,
      );
      addTearDown(c.close);
      final done = c.connect('stripe');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      c.resumed();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(c.state.pendingId, isNull);
      expect(c.state.item('stripe')!.state, ConnectorState.connected);
      expect(c.state.item('stripe')!.tools, 9);
      await done;
    });

    test('a connect the server refuses shows its code and clears the pending one', () async {
      final source = FakeConnectorsSource()
        ..items = [connector('notion')]
        ..connectError = 'limit';
      final c = cubit(source);
      await c.connect('notion');
      expect(c.state.error, 'limit');
      expect(c.state.pendingId, isNull);
    });

    test('a server needing no auth connects without opening a page', () async {
      final opened = <Uri>[];
      final source = FakeConnectorsSource()..items = [connector('notion')];
      final c = cubit(source, opened: opened);
      await c.connect('notion');
      expect(opened, isEmpty);
      expect(c.state.item('notion')!.state, ConnectorState.connected);
    });

    test('a browser that never opened leaves nothing pending and starts no poll', () async {
      final source = FakeConnectorsSource()
        ..items = [connector('notion')]
        ..connectResult = const ConnectAuthorize('https://auth.example/notion');
      final c = ConnectorsCubit(source, open: (_) async => false);
      addTearDown(c.close);
      await c.connect('notion');
      expect(c.state.pendingId, isNull);
      expect(source.listCalls, 0);
    });

    test('addCustom adds the server and starts connecting it once the sheet can close', () async {
      final source = FakeConnectorsSource()
        ..connectResult = const ConnectAuthorize('https://auth.example/custom')
        ..script.add([
          connector(
            'custom_ab12',
            group: 'custom',
            custom: true,
            url: 'https://mcp.example/mcp',
            state: ConnectorState.connected,
          ),
        ]);
      final c = cubit(source);
      expect(await c.addCustom('https://mcp.example/mcp', name: 'Tim'), isNull);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(source.calls, ['addCustom https://mcp.example/mcp', 'list', 'connect custom_ab12', 'list']);
      expect(c.state.item('custom_ab12')!.custom, isTrue);
      expect(c.state.item('custom_ab12')!.state, ConnectorState.connected);
      expect(c.state.pendingId, isNull);
    });

    test('addCustom answers the refused url with its code', () async {
      final source = FakeConnectorsSource()..addError = 'private_address';
      final c = cubit(source);
      expect(await c.addCustom('https://10.0.0.1/mcp'), 'private_address');
      expect(c.state.error, 'private_address');
      expect(source.calls, ['addCustom https://10.0.0.1/mcp']);
    });

    test('disconnect reloads; a refusal keeps the list and carries the code', () async {
      final source = FakeConnectorsSource()
        ..items = [
          connector('notion', state: ConnectorState.connected),
          connector('linear', state: ConnectorState.connected),
        ];
      final c = cubit(source);
      await c.load();
      await c.disconnect('notion');
      expect(c.state.item('notion')!.state, ConnectorState.available);
      source.disconnectError = 'not_found';
      await c.disconnect('notion');
      expect(c.state.error, 'not_found');
      expect(c.state.items.length, 2);
    });

    test('resumed reloads the list, so a callback in the browser shows up', () async {
      final source = FakeConnectorsSource()..items = [connector('notion', state: ConnectorState.connected)];
      final c = cubit(source);
      c.resumed();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(source.listCalls, 1);
      expect(c.state.item('notion')!.state, ConnectorState.connected);
    });

    test('resumed respects TTL on normal focus changes and forces once after an OAuth browser flow', () async {
      final server = _Server()..rows = {'connectors': [row('notion', state: 'available')]};
      final repo = ConnectorsRepository(ApiClient(sessions: MemSessions(), cacheStore: MemCacheStore(), adapter: server));
      final c = ConnectorsCubit(
        repo,
        pollEvery: const Duration(milliseconds: 5),
        pollFor: const Duration(milliseconds: 15),
        open: (_) async => true,
      );
      addTearDown(c.close);

      await c.load();
      expect(server.calls.where((s) => s == 'GET /connectors'), hasLength(1));

      // normal alt-tab within TTL: no extra network call
      c.resumed();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(server.calls.where((s) => s == 'GET /connectors'), hasLength(1));

      // after OAuth browser flow times out, first resumed() forces a network check, second respects TTL again
      await c.connect('notion');
      final beforeResume = server.calls.where((s) => s == 'GET /connectors').length;
      server.rows = {'connectors': [row('notion', state: 'connected')]};
      c.resumed();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(server.calls.where((s) => s == 'GET /connectors').length, beforeResume + 1);
      expect(c.state.item('notion')!.state, ConnectorState.connected);

      c.resumed();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(server.calls.where((s) => s == 'GET /connectors').length, beforeResume + 1);
    });
  });
}
