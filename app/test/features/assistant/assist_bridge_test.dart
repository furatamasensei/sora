import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/assistant/engine/assist_bridge.dart';
import 'package:sora/features/assistant/engine/engine_texts.dart';
import 'package:sora/features/assistant/engine/sora_view.dart';
import 'package:sora/features/assistant/engine/voice_loop.dart' show cardSilence;
import 'package:sora/l10n/l10n.dart';

SoraView view({String listen = 'awake', String heard = '', int heardId = 0, String reply = '', bool signedOut = false}) => SoraView(
  listen: listen,
  heard: heard,
  heardId: heardId,
  speakLevel: 0,
  micLevel: 0,
  userVoice: false,
  enrollStep: 0,
  enrollTotal: 0,
  enrollLine: '',
  aiMissing: const [],
  aiHint: '',
  activity: '',
  reply: reply,
  voice: 0.5,
  wake: 'sora',
  providers: '',
  hasTts: true,
  speak: true,
  log: const [],
  notice: '',
  signedOut: signedOut,
);

void main() {
  setUp(() => engineTexts = lookupAppLocalizations(const Locale('id')));

  test('the card follows Sora: listening, thinking, speaking', () {
    expect(cardView(view(), speaking: false)['state'], 'listening');
    expect(cardView(view(listen: 'busy', heard: 'ini apa?'), speaking: false), {'state': 'thinking', 'heard': 'ini apa?', 'reply': '', 'note': ''});
    expect(cardView(view(listen: 'busy', reply: 'Itu bebek.'), speaking: true)['state'], 'speaking');
  });

  test('before Sora runs, and signed out: a plain note', () {
    expect(cardView(null, speaking: false)['note'], 'Menyiapkan Sora…');
    expect(cardView(view(signedOut: true), speaking: false)['note'], 'Masuk ke app Sora dulu');
  });

  test("a reopened card starts empty: the last session's words are not shown again", () {
    final old = view(heard: 'ini apa?', heardId: 4, reply: 'Itu bebek.');
    final base = AssistBase.of(old);
    expect(cardView(old, speaking: false, base: base), {'state': 'listening', 'heard': '', 'reply': '', 'note': ''});
    final next = view(listen: 'busy', heard: 'jenisnya?', heardId: 5, reply: 'Itu bebek.');
    expect(cardView(next, speaking: false, base: base)['heard'], 'jenisnya?', reason: 'new words show');
    expect(cardView(next, speaking: false, base: base)['reply'], '', reason: 'the old reply still in the view stays hidden');
    final answered = view(listen: 'busy', heard: 'jenisnya?', heardId: 5, reply: 'Bebek mandarin.');
    expect(cardView(answered, speaking: true, base: base)['reply'], 'Bebek mandarin.');
  });

  test('preserves openui, plan, and file blocks in card reply for rendering', () {
    const uiReply = 'Ada 5 tempat makan.\n\n```openui\nroot = Carousel([p1])\n```';
    expect(cardView(view(reply: uiReply), speaking: true)['reply'], uiReply);
    const planReply = 'Rencana:\n```plan\n{"id":"1"}\n```\nSiap?';
    expect(cardView(view(reply: planReply), speaking: true)['reply'], planReply);
    const fileReply = 'Filenya:\n```file\n{"name":"a.pdf"}\n```';
    expect(cardView(view(reply: fileReply), speaking: true)['reply'], fileReply);
  });

  test('cardSilent detects silence and cardSilence is 30s', () {
    expect(cardSilence, const Duration(seconds: 30));
    expect(cardSilent(null, speaking: false), isTrue);
    expect(cardSilent(view(), speaking: false), isTrue);
    expect(cardSilent(view(listen: 'busy'), speaking: false), isFalse);
    expect(cardSilent(view(), speaking: true), isFalse);
    expect(
      cardSilent(
        SoraView(
          listen: 'awake',
          heard: '',
          heardId: 0,
          speakLevel: 0,
          micLevel: 0.5,
          userVoice: true,
          enrollStep: 0,
          enrollTotal: 0,
          enrollLine: '',
          aiMissing: const [],
          aiHint: '',
          activity: '',
          reply: '',
          voice: 0.5,
          wake: 'sora',
          providers: '',
          hasTts: true,
          speak: true,
          log: const [],
          notice: '',
          signedOut: false,
        ),
        speaking: false,
      ),
      isFalse,
    );
  });
}
