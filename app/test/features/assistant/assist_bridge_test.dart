import 'package:flutter_test/flutter_test.dart';
import 'package:yui_companion/features/assistant/engine/assist_bridge.dart';
import 'package:yui_companion/features/assistant/engine/sora_view.dart';

SoraView view({String listen = 'awake', String heard = '', String reply = '', bool signedOut = false}) => SoraView(
  listen: listen,
  heard: heard,
  heardId: 0,
  speakLevel: 0,
  micLevel: 0,
  userVoice: false,
  ear: true,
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
  test('the card follows Sora: listening, thinking, speaking', () {
    expect(cardView(view(), speaking: false)['state'], 'listening');
    expect(cardView(view(listen: 'busy', heard: 'ini apa?'), speaking: false), {'state': 'thinking', 'heard': 'ini apa?', 'reply': '', 'note': ''});
    expect(cardView(view(listen: 'busy', reply: 'Itu bebek.'), speaking: true)['state'], 'speaking');
  });

  test('before Sora runs, and signed out: a plain note', () {
    expect(cardView(null, speaking: false)['note'], 'Menyiapkan Sora…');
    expect(cardView(view(signedOut: true), speaking: false)['note'], 'Masuk ke app Sora dulu');
  });
}
