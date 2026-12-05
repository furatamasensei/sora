import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/assistant/engine/live_events.dart';

void main() {
  test('setupComplete is ready', () {
    expect(parseLiveMessage('{"setupComplete":{}}').single, isA<LiveReady>());
  });

  test('a server message holds audio, transcripts and the turn end together', () {
    final pcm = Int16List.fromList([1, -2, 300]);
    final msg = jsonEncode({
      'serverContent': {
        'modelTurn': {
          'parts': [
            {'inlineData': {'mimeType': 'audio/pcm;rate=24000', 'data': base64Encode(pcm.buffer.asUint8List())}},
          ],
        },
        'inputTranscription': {'text': 'halo'},
        'outputTranscription': {'text': 'hai'},
        'turnComplete': true,
      },
    });
    final e = parseLiveMessage(msg);
    expect(e, hasLength(4));
    expect((e[0] as LiveAudio).pcm, pcm);
    expect((e[1] as LiveHeard).text, 'halo');
    expect((e[2] as LiveSaid).text, 'hai');
    expect(e[3], isA<LiveTurnDone>());
  });

  test('interrupted and goAway', () {
    expect(parseLiveMessage('{"serverContent":{"interrupted":true}}').single, isA<LiveInterrupted>());
    expect((parseLiveMessage('{"goAway":{"timeLeft":"5s"}}').single as LiveClosed).reason, 'goAway');
  });

  test('tool calls keep id, name and args', () {
    final e = parseLiveMessage(
      '{"toolCall":{"functionCalls":[{"id":"a","name":"weather","args":{"city":"Bandung"}},{"id":"b","name":"notes"}]}}',
    );
    final first = e[0] as LiveToolCall;
    expect((first.id, first.name), ('a', 'weather'));
    expect(first.args, {'city': 'Bandung'}); // a record compares maps by identity, so the args are checked alone
    expect((e[1] as LiveToolCall).args, isEmpty);
  });

  test('garbage and empty messages hold nothing', () {
    expect(parseLiveMessage('not json'), isEmpty);
    expect(parseLiveMessage('[1]'), isEmpty);
    expect(parseLiveMessage('{"serverContent":{"modelTurn":{"parts":[{"inlineData":{"data":""}}]}}}'), isEmpty);
  });

  test('builders produce the wire shape', () {
    expect(jsonDecode(setupMsg('models/m')), {'setup': {'model': 'models/m'}});
    final a = jsonDecode(audioMsg(Int16List.fromList([1, 2]))) as Map;
    final audio = a['realtimeInput']['audio'] as Map;
    expect(audio['mimeType'], 'audio/pcm;rate=16000');
    expect(base64Decode(audio['data'] as String), [1, 0, 2, 0]);
    expect(jsonDecode(toolResponseMsg('a', 'weather', 'cerah')), {
      'toolResponse': {
        'functionResponses': [
          {'id': 'a', 'name': 'weather', 'response': {'result': 'cerah'}},
        ],
      },
    });
  });
}
