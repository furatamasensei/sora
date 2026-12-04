import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sora/core/network/api_client.dart';
import 'package:sora/features/chat/data/chat_event.dart';
import 'package:sora/features/chat/data/chat_transport_web.dart';

import '../../support/fake_server.dart';

/// A server that answers `POST /chat` with a real text/event-stream body (the scripted one only speaks JSON).
class SseServer implements HttpClientAdapter {
  SseServer(this.frames, {this.status = 200, this.body});
  final String frames;
  final int status;
  /// Overrides the body (a JSON refusal, for instance).
  final Object? body;
  final seen = <Object?>[];

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<List<int>>? input, Future<void>? cancel) async {
    final text = input == null ? '' : await utf8.decodeStream(input);
    if (text.isNotEmpty) seen.add(jsonDecode(text));
    if (body != null) return ResponseBody.fromString(jsonEncode(body), status, headers: {Headers.contentTypeHeader: [Headers.jsonContentType]});
    return ResponseBody.fromString(frames, status, headers: {Headers.contentTypeHeader: ['text/event-stream']});
  }

  @override
  void close({bool force = false}) {}
}

ApiClient clientFor(SseServer server) =>
    ApiClient(sessions: MemSessions('tok'), cacheStore: MemCacheStore(), adapter: server);

void main() {
  test('a turn shows the page its own reply: start, activity, part, done', () async {
    final server = SseServer('data: {"kind":"start","id":1}\n\n'
        'data: {"kind":"activity","id":1,"text":"activity.lists"}\n\n'
        'data: {"kind":"part","id":1,"text":"Dua to-do."}\n\n'
        'data: {"kind":"done","id":1,"text":"Dua to-do."}\n\n');
    final chat = WebChat(api: clientFor(server));
    final events = <ChatEvent>[];
    final done = chat.events.listen(events.add);
    final ended = chat.events.firstWhere((e) => e.kind == 'done');

    chat.send('apa to-do aku?');
    await ended;
    await done.cancel();

    expect(events.map((e) => e.kind), ['user', 'start', 'activity', 'part', 'done']);
    expect(events.first.text, 'apa to-do aku?');
    // the server's reply id is remapped onto the bubble the page opened
    expect(events.skip(1).every((e) => e.id == events[1].id), isTrue);
    expect(events.last.text, 'Dua to-do.');
  });

  test('the next turn carries the exchange before it, and the browser offset', () async {
    final server = SseServer('data: {"kind":"done","id":1,"text":"Hai!"}\n\n');
    final chat = WebChat(api: clientFor(server));
    final firstDone = chat.events.firstWhere((e) => e.kind == 'done');
    chat.send('halo');
    await firstDone;
    final secondDone = chat.events.firstWhere((e) => e.kind == 'done');
    chat.send('lagi');
    await secondDone;

    final firstTurn = server.seen.first! as Map;
    final secondTurn = server.seen.last! as Map;
    expect(firstTurn['history'], isEmpty, reason: 'the first turn has nothing before it');
    expect(secondTurn['history'], [
      {'role': 'user', 'content': 'halo'},
      {'role': 'assistant', 'content': 'Hai!'},
    ]);
    expect(secondTurn['tz'], DateTime.now().timeZoneOffset.inMinutes);
  });

  test('a refused account ends the reply with the app\'s own code', () async {
    final server = SseServer('', status: 402, body: {'code': 'subscription_inactive'});
    final chat = WebChat(api: clientFor(server));
    final ended = chat.events.firstWhere((e) => e.kind == 'failed');
    chat.send('halo');
    expect((await ended).text, 'error.subscription');
  });

  test('a month over its quota says so, and a new session clears the conversation', () async {
    final server = SseServer('', status: 402, body: {'code': 'quota_exceeded'});
    final chat = WebChat(api: clientFor(server));
    final failed = chat.events.firstWhere((e) => e.kind == 'failed');
    chat.send('halo');
    expect((await failed).text, 'error.quota');

    final cleared = chat.events.firstWhere((e) => e.kind == 'session');
    chat.newSession();
    expect((await cleared).turns, isEmpty);
  });

  test('without a client the reply fails plainly instead of hanging', () async {
    final chat = WebChat(api: null);
    final failed = chat.events.firstWhere((e) => e.kind == 'failed');
    chat.send('halo');
    expect((await failed).text, 'error.chatFailed');
  });
}