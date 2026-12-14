import 'dart:async';

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/chat/bloc/chat_cubit.dart';
import 'package:sora/features/chat/data/chat_bridge.dart';
import 'package:sora/features/chat/data/chat_event.dart';

import '../../support/recording_analytics.dart';

class FakeRater {
  final sent = <Map<String, String>>[];
  Future<bool> call({
    required String message,
    required String rating,
    required String question,
    required String answer,
  }) async {
    sent.add({'message': message, 'rating': rating, 'question': question, 'answer': answer});
    return true;
  }
}

class FakeBridge implements ChatBridge {
  final calls = <String>[];
  @override
  void send(String text, {Attachment? attachment}) =>
      calls.add('send:$text${attachment == null ? '' : '+${attachment.name}'}');
  @override
  void stop() => calls.add('stop');
  @override
  void voice(bool on) => calls.add('voice:$on');
  @override
  void speak(String text) => calls.add('speak:$text');
  @override
  void newSession() => calls.add('new');
  @override
  void open(String id) => calls.add('open:$id');
  @override
  Future<Uint8List?> image(String id) async => id == 'ph1' ? Uint8List.fromList([9]) : null;

  @override
  Future<String?> linkTitle(String url) async => null;
}

ChatEvent ev(String kind, {String session = 's1', int id = 0, String text = '', String turns = ''}) =>
    ChatEvent(kind: kind, session: session, id: id, text: text, turns: turns);

void main() {
  late StreamController<ChatEvent> events;
  late FakeBridge bridge;
  late ChatCubit cubit;
  late FakeRater rater;

  setUp(() {
    events = StreamController<ChatEvent>();
    bridge = FakeBridge();
    rater = FakeRater();
    cubit = ChatCubit(bridge: bridge, events: events.stream, rate: rater.call);
  });
  tearDown(() => cubit.close());

  Future<void> flush() => Future<void>.delayed(Duration.zero);

  test('behaviour reaches analytics, never the words', () async {
    final seen = RecordingAnalytics();
    final events = StreamController<ChatEvent>();
    final c = ChatCubit(bridge: bridge, events: events.stream, rate: rater.call, analytics: seen);
    c.send('rahasia', attachment: Attachment(name: 'a.jpg', mime: 'image/jpeg', bytes: Uint8List(1)));
    events
      ..add(ev('user', id: 0, text: 'rahasia'))
      ..add(ev('tool', id: 1, text: 'cari_web'))
      ..add(ev('start', id: 1))
      ..add(ev('done', id: 1, text: 'jawaban rahasia'))
      ..add(ev('mode', text: 'voice'))
      ..add(ev('user', id: 2, text: 'lagi'))
      ..add(ev('start', id: 3))
      ..add(ev('failed', id: 3, text: 'Kuota Sora bulan ini sudah habis.'));
    await flush();
    await c.rate(c.state.messages.firstWhere((m) => !m.fromUser), 'up');
    expect(seen.events, [
      'attachment {type: image}',
      'turn {mode: text}',
      'tool_used {tool: cari_web}',
      'reply_done',
      'turn {mode: voice}',
      'reply_failed {reason: quota}',
      'reply_rated {rating: up}',
    ]);
    expect(seen.events.join(), isNot(contains('rahasia')));
    await c.close();
  });

  test('a sent message shows at once, then the reply grows and ends', () async {
    expect(cubit.state.messages, isEmpty);
    expect(cubit.state.voice, isFalse, reason: 'text mode by default');
    cubit.send('  pelangi?  ');
    expect(bridge.calls, ['send:pelangi?']);
    expect(cubit.state.messages.single.text, 'pelangi?');
    expect(cubit.state.messages.single.fromUser, isTrue);
    events
      ..add(ev('user', id: 0, text: 'pelangi?'))
      ..add(ev('start', id: 1))
      ..add(ev('part', id: 1, text: 'Pelangi '))
      ..add(ev('part', id: 1, text: 'Pelangi muncul'));
    await flush();
    expect(cubit.state.messages, hasLength(2), reason: 'the hub echo replaces the shown message, no duplicate');
    expect(cubit.state.messages.last.text, 'Pelangi muncul');
    expect(cubit.state.writing, isTrue);
    cubit.send('lagi');
    expect(bridge.calls, ['send:pelangi?'], reason: 'no sending while Sora writes');
    events.add(ev('done', id: 1, text: 'Pelangi muncul saat hujan.'));
    await flush();
    expect(cubit.state.messages.last.text, 'Pelangi muncul saat hujan.');
    expect(cubit.state.messages.last.status, ReplyStatus.done);
    expect(cubit.state.writing, isFalse);
  });

  test('what Sora remembered stays beside the reply, not in its text', () async {
    events
      ..add(ev('user', id: 0, text: 'aku alergi udang'))
      ..add(ev('start', id: 1))
      ..add(ev('part', id: 1, text: 'Siap, aku catat.'))
      ..add(ev('memory', id: 1, text: 'Alergi udang'))
      ..add(ev('done', id: 1, text: 'Siap, aku catat.'));
    await flush();
    expect(cubit.state.messages.last.memories, ['Alergi udang']);
    expect(cubit.state.messages.last.text, 'Siap, aku catat.');
  });

  test('activity before text, stop, and a plain failure note', () async {
    events
      ..add(ev('user', id: 0, text: 'kurs?'))
      ..add(ev('start', id: 1))
      ..add(ev('activity', id: 1, text: 'Mencari di web…'));
    await flush();
    expect(cubit.state.messages.last.activity, 'Mencari di web…');
    cubit.stop();
    expect(bridge.calls, ['stop']);
    events.add(ev('stopped', id: 1, text: 'Kurs'));
    await flush();
    expect(cubit.state.messages.last.status, ReplyStatus.stopped);
    events
      ..add(ev('user', id: 2, text: 'lagi'))
      ..add(ev('start', id: 3))
      ..add(ev('failed', id: 3, text: 'Maaf, Sora gagal menjawab. Coba kirim lagi.'));
    await flush();
    expect(cubit.state.messages.last.status, ReplyStatus.failed);
    expect(cubit.state.messages.last.text, contains('Coba kirim lagi'));
  });

  test('asking for voice mode shows it at once, so Back ends it even before the hub answers; a refusal turns it off', () async {
    cubit.setVoice(true);
    expect(cubit.state.voice, isTrue, reason: 'no wait for the mode event from the hub');
    events.add(ev('mode', text: 'text')); // the hub could not start it
    await flush();
    expect(cubit.state.voice, isFalse);
    cubit.setVoice(false);
    expect(cubit.state.voice, isFalse);
  });

  test('voice mode follows the hub, and a spoken turn joins the conversation', () async {
    cubit.setVoice(true);
    expect(bridge.calls, ['voice:true']);
    events.add(ev('mode', text: 'voice'));
    await flush();
    expect(cubit.state.voice, isTrue);
    events
      ..add(ev('user', id: 0, text: 'yang tadi?'))
      ..add(ev('start', id: 1))
      ..add(ev('done', id: 1, text: 'Itu.'))
      ..add(ev('mode', text: 'text'));
    await flush();
    expect(cubit.state.voice, isFalse, reason: 'the talk ended: back to text mode');
    expect(cubit.state.messages.map((m) => m.text), ['yang tadi?', 'Itu.']);
  });

  test('an opened conversation shows its turns; a new one starts empty', () async {
    cubit.open('old');
    expect(bridge.calls, ['open:old']);
    events.add(
      ev(
        'session',
        session: 'old',
        turns: '[{"role":"user","text":"nama kucingku Milo"},{"role":"assistant","text":"Oke."}]',
      ),
    );
    await flush();
    expect(cubit.state.session, 'old');
    expect(cubit.state.messages.map((m) => (m.fromUser, m.text)), [(true, 'nama kucingku Milo'), (false, 'Oke.')]);
    cubit.newChat();
    events.add(ev('session', session: 'fresh', turns: '[]'));
    await flush();
    expect(cubit.state.messages, isEmpty);
    expect(bridge.calls.last, 'new');
  });

  test('a reopened conversation keeps the photo the user sent, by its id', () async {
    events.add(ev('session', session: 'old', turns: '[{"role":"user","text":"sudah","image":"ph1"},{"role":"assistant","text":"Oke."}]'));
    await flush();
    expect(cubit.state.messages.map((m) => m.imageId), ['ph1', null]);
    expect(await cubit.image('ph1'), [9]);
  });

  test('a rating sends the stored form of the exchange, never the secret shown on screen', () async {
    events
      ..add(ev('user', session: 'talk', id: 0, text: 'sandi wifi?'))
      ..add(ev('start', session: 'talk', id: 1))
      ..add(ev('done', session: 'talk', id: 1, text: 'Sandinya rahasia123.', turns: 'Sandinya [rahasia].'));
    await flush();
    final reply = cubit.state.messages.last;
    expect(reply.text, 'Sandinya rahasia123.', reason: 'the screen shows the real note');
    await cubit.rate(reply, 'down');
    expect(rater.sent.single, {
      'message': 'talk_1',
      'rating': 'down',
      'question': 'sandi wifi?',
      'answer': 'Sandinya [rahasia].',
    });
    expect(cubit.state.messages.last.rating, 'down');
    await cubit.rate(cubit.state.messages.last, 'up');
    expect(cubit.state.messages.last.rating, 'up', reason: 'changeable');
  });

  test('a photo goes with the words and stays on the message when the hub echoes it', () async {
    final photo = Attachment(name: 'struk.jpg', mime: 'image/jpeg', bytes: Uint8List.fromList([1, 2]));
    cubit.send('Lihat foto ini.', attachment: photo);
    expect(bridge.calls, ['send:Lihat foto ini.+struk.jpg'], reason: 'the words typed on the composer go with the photo');
    events.add(ev('user', id: 0, text: 'Lihat foto ini.'));
    await flush();
    expect(cubit.state.messages.single.attachment, same(photo));
    expect(cubit.state.messages.single.id, 0);
  });

  test("Sora's title shows once made, and a new conversation starts without one", () async {
    events.add(ev('session', turns: '[]'));
    await flush();
    expect(cubit.state.title, '');
    events.add(ev('title', text: 'Mencari Warung Bakso'));
    await flush();
    expect(cubit.state.title, 'Mencari Warung Bakso');
    events.add(ev('session', session: 's2', turns: '[]'));
    await flush();
    expect(cubit.state.title, '');
  });
}
