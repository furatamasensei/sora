import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sora/core/network/api_client.dart';
import 'package:sora/features/assistant/engine/device_tools.dart';
import 'package:sora/features/chat/data/chat_event.dart';
import 'package:sora/features/chat/data/chat_transport_server.dart';

import '../../support/fake_server.dart';

/// A server that answers \`POST /chat\` with a real text/event-stream body (the scripted one only speaks JSON), one
/// body per request; a request past the last body gets an empty stream (the session save after a reply). It also
/// serves \`/sessions\` when [sessions] is set.
class SseServer implements HttpClientAdapter {
  SseServer(Object frames, {this.status = 200, this.body, this.sessions})
    : frames = frames is List
          ? List.of(frames.cast<String>())
          : [frames as String];
  final List<String> frames;
  final int status;

  /// Overrides the body (a JSON refusal, for instance).
  final Object? body;

  /// The account's stored talks, as \`GET /sessions\` answers them.
  final Map<String, Object?>? sessions;
  final seen = <Object?>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<List<int>>? input,
    Future<void>? cancel,
  ) async {
    final text = input == null ? '' : await utf8.decodeStream(input);
    if (text.isNotEmpty) seen.add(jsonDecode(text));
    if (sessions != null && o.method == 'GET' && o.path == '/sessions') {
      return ResponseBody.fromString(
        jsonEncode(sessions),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (body != null) {
      return ResponseBody.fromString(
        jsonEncode(body),
        status,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    return ResponseBody.fromString(
      frames.isEmpty ? '' : frames.removeAt(0),
      status,
      headers: {
        Headers.contentTypeHeader: ['text/event-stream'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

ApiClient clientFor(SseServer server) => ApiClient(
  sessions: MemSessions('tok'),
  cacheStore: MemCacheStore(),
  adapter: server,
);

const alarmSpec = {
  'type': 'function',
  'function': {
    'name': 'pasang_alarm',
    'description': 'Pasang alarm',
    'parameters': {
      'type': 'object',
      'properties': {
        'jam': {'type': 'string'},
      },
    },
  },
};

void main() {
  test(
    'a turn shows the page its own reply: start, activity, part, done',
    () async {
      final server = SseServer(
        'data: {"kind":"start","id":1}\n\n'
        'data: {"kind":"activity","id":1,"text":"activity.lists"}\n\n'
        'data: {"kind":"part","id":1,"text":"Dua to-do."}\n\n'
        'data: {"kind":"done","id":1,"text":"Dua to-do."}\n\n',
      );
      final chat = ServerChat(api: clientFor(server));
      final events = <ChatEvent>[];
      final done = chat.events.listen(events.add);
      final ended = chat.events.firstWhere((e) => e.kind == 'done');

      chat.send('apa to-do aku?');
      await ended;
      await done.cancel();

      expect(events.map((e) => e.kind), [
        'user',
        'start',
        'activity',
        'part',
        'done',
      ]);
      expect(events.first.text, 'apa to-do aku?');
      // the server's reply id is remapped onto the bubble the page opened
      expect(events.skip(1).every((e) => e.id == events[1].id), isTrue);
      expect(events.last.text, 'Dua to-do.');
    },
  );

  test(
    'the next turn carries the exchange before it, and the browser offset',
    () async {
      final server = SseServer(
        'data: {"kind":"done","id":1,"text":"Hai!"}\n\n',
      );
      final chat = ServerChat(api: clientFor(server));
      final firstDone = chat.events.firstWhere((e) => e.kind == 'done');
      chat.send('halo');
      await firstDone;
      final secondDone = chat.events.firstWhere((e) => e.kind == 'done');
      chat.send('lagi');
      await secondDone;

      final turns = server.seen
          .whereType<Map>()
          .where((b) => b['text'] != null)
          .toList();
      final firstTurn = turns.first;
      final secondTurn = turns[1];
      expect(
        firstTurn['history'],
        isEmpty,
        reason: 'the first turn has nothing before it',
      );
      expect(secondTurn['history'], [
        {'role': 'user', 'content': 'halo'},
        {'role': 'assistant', 'content': 'Hai!'},
      ]);
      expect(secondTurn['tz'], DateTime.now().timeZoneOffset.inMinutes);
    },
  );

  test('a refused account ends the reply with the app\'s own code', () async {
    final server = SseServer(
      '',
      status: 402,
      body: {'code': 'subscription_inactive'},
    );
    final chat = ServerChat(api: clientFor(server));
    final ended = chat.events.firstWhere((e) => e.kind == 'failed');
    chat.send('halo');
    expect((await ended).text, 'error.subscription');
  });

  test(
    'a month over its quota says so, and a new session clears the conversation',
    () async {
      final server = SseServer(
        '',
        status: 402,
        body: {'code': 'quota_exceeded'},
      );
      final chat = ServerChat(api: clientFor(server));
      final failed = chat.events.firstWhere((e) => e.kind == 'failed');
      chat.send('halo');
      expect((await failed).text, 'error.quota');

      final cleared = chat.events.firstWhere((e) => e.kind == 'session');
      chat.newSession();
      expect((await cleared).turns, isEmpty);
    },
  );

  test('without a client the reply fails plainly instead of hanging', () async {
    final chat = ServerChat(api: null);
    final failed = chat.events.firstWhere((e) => e.kind == 'failed');
    chat.send('halo');
    expect((await failed).text, 'error.chatFailed');
  });

  test(
    'a device call runs the phone tool and its result continues the same reply',
    () async {
      final server = SseServer([
        'data: {"kind":"start","id":1}\n\n'
            'data: {"kind":"activity","id":1,"text":"activity.alarm"}\n\n'
            'data: {"kind":"device_call","id":1,"call":{"id":"call_1","name":"pasang_alarm","args":{"jam":"06:00"}}}\n\n',
        'data: {"kind":"part","id":1,"text":"Alarm 06:00"}\n\n'
            'data: {"kind":"done","id":1,"text":"Alarm 06:00 sudah dipasang."}\n\n',
      ]);
      final ran = <String>[];
      final devices = DeviceTools(
        specs: [alarmSpec],
        runner: (name, args) async {
          ran.add('$name $args');
          return (text: 'alarm dipasang 06:00', image: null);
        },
      );
      final chat = ServerChat(api: clientFor(server), devices: devices);
      final events = <ChatEvent>[];
      final seen = chat.events.listen(events.add);
      final ended = chat.events.firstWhere((e) => e.kind == 'done');

      chat.send('pasang alarm jam 6');
      await ended;
      await seen.cancel();

      expect(ran, ['pasang_alarm {jam: 06:00}']);
      final first = server.seen.first! as Map;
      final second = server.seen[1] as Map;
      expect(first['resume'], isNull);
      expect(first['device_tools'], [alarmSpec]);
      expect(
        first['text'],
        second['text'],
        reason: 'the resumed turn is the same message',
      );
      expect(second['resume'], {
        'call': {
          'id': 'call_1',
          'name': 'pasang_alarm',
          'args': {'jam': '06:00'},
        },
        'result': {'text': 'alarm dipasang 06:00'},
      });
      expect(events.map((e) => e.kind), [
        'user',
        'start',
        'activity',
        'part',
        'done',
      ]);
      expect(
        events.every((e) => e.id == events[1].id),
        isTrue,
        reason: 'one reply bubble, filled by both requests',
      );
      expect(events.last.text, 'Alarm 06:00 sudah dipasang.');
    },
  );

  test('a device call past the fourth ends the reply instead of looping the phone', () async {
    final call =
        'data: {"kind":"device_call","id":1,"call":{"id":"call","name":"pasang_alarm","args":{}}}\n\n';
    final server = SseServer(List.filled(6, call));
    final chat = ServerChat(
      api: clientFor(server),
      devices: DeviceTools(
        specs: [alarmSpec],
        runner: (name, args) async => (text: 'ok', image: null),
      ),
    );
    final failed = chat.events.firstWhere((e) => e.kind == 'failed');
    chat.send('pasang alarm');
    expect((await failed).text, 'error.chatFailed');
    expect(
      server.seen,
      hasLength(5),
      reason: 'the first request and four answered device calls',
    );
  });

  test('a finished turn is stored, drops the oldest talk past fifty, and opens again', () async {
    final stored = <String, Object?>{
      for (var i = 0; i < 50; i++)
        'sora-old$i': {
          'started': i,
          'updated': i,
          'device': 'HP',
          'turns': [
            {'role': 'user', 'text': 'lama $i'},
          ],
        },
    };
    final server = SseServer(
      'data: {"kind":"done","id":1,"text":"Hai!"}\n\n',
      sessions: stored,
    );
    final chat = ServerChat(api: clientFor(server));
    final ended = chat.events.firstWhere((e) => e.kind == 'done');
    chat.send('halo');
    await ended;

    final id = await _savedId(server);
    final save = server.seen.whereType<Map>().lastWhere(
      (b) => b.containsKey(id),
    );
    expect(
      save['sora-old0'],
      isNull,
      reason: 'the least recently active talk is dropped',
    );
    expect(save['sora-old49'], isNotNull);

    stored[id] = save[id]! as Map<String, Object?>;
    final opened = ServerChat(api: clientFor(server));
    final session = opened.events.firstWhere((e) => e.kind == 'session');
    opened.open(id);
    expect((await session).turns, contains('halo'));
  });
}

/// The talk key the turn saved, once the save request has gone out.
Future<String> _savedId(SseServer server) async {
  for (var i = 0; i < 200; i++) {
    for (final b in server.seen.whereType<Map>()) {
      final keys = b.entries
          .where((e) => e.value is Map && (e.value as Map)['turns'] != null)
          .map((e) => '${e.key}')
          .toList();
      if (keys.isNotEmpty) return keys.first;
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('the turn was never stored');
}
