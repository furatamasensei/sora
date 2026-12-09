import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/assistant/engine/assist_bridge.dart';
import 'package:sora/features/assistant/engine/engine_texts.dart';
import 'package:sora/features/assistant/engine/sora_view.dart';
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

  test('strips openui, plan, and file blocks from card reply', () {
    expect(
      cardView(view(reply: 'Ada 5 tempat makan.\n\n```openui\nroot = Carousel([p1])\n```'), speaking: true)['reply'],
      'Ada 5 tempat makan.',
    );
    expect(
      cardView(view(reply: 'Sedang cari...\n```openui\nroot = Carousel(['), speaking: false)['reply'],
      'Sedang cari...',
    );
    expect(
      cardView(view(reply: 'Rencana:\n```plan\n{"id":"1"}\n```\nSiap?'), speaking: true)['reply'],
      'Rencana:\n\nSiap?',
    );
    expect(
      cardView(view(reply: 'Filenya:\n```file\n{"name":"a.pdf"}\n```'), speaking: true)['reply'],
      'Filenya:',
    );
  });
}
