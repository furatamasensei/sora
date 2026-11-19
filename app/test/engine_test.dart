import 'package:flutter_test/flutter_test.dart';
import 'package:yui_companion/engine.dart';
import 'package:yui_companion/src/bindings/bindings.dart';

UiView _ui({double micVoice = 0, bool micSpeaking = false, List<String> aiMissing = const [], String notice = ''}) => UiView(
  mics: const [],
  speakers: const [],
  cameras: const [],
  unpaired: false,
  pairSeq: 0,
  pairState: '',
  pairText: '',
  ports: const [],
  port: '',
  connected: false,
  linkState: 'off',
  linkText: '',
  phoneLinked: false,
  presenceState: '',
  presenceText: '',
  presenceHint: '',
  infoText: '',
  infoHint: '',
  corrupt: 0,
  aiMissing: aiMissing,
  envPath: '/x/.env',
  listen: 'idle',
  listenText: '',
  wake: 'sora',
  providers: '',
  costText: '',
  standalone: '',
  hasTts: false,
  speak: false,
  voice: -1,
  enrollStep: 0,
  enrollTotal: 0,
  enrollLine: '',
  chat: const [],
  camAwake: false,
  micSpeaking: micSpeaking,
  micLevel: 0.2,
  micVoice: micVoice,
  micRms: 0,
  wave: const [],
  aps: const [],
  wifiScanning: false,
  wifiText: '',
  ble: const [],
  bleScanning: false,
  bleAdv: false,
  log: const [],
  notice: notice,
  heard: '',
  heardId: 0,
  speakLevel: 0,
  activity: '',
  reply: '',
);

void main() {
  test('phone view maps', () {
    final v = SoraView.fromPhone(
      const PhoneView(
        aiMissing: ['GROQ_API_KEY'],
        listen: 'awake',
        wake: 'sora',
        providers: 'p',
        hasTts: true,
        speak: true,
        voice: 0.4,
        enrollStep: 0,
        enrollTotal: 3,
        enrollLine: '',
        ear: true,
        micSpeaking: true,
        micLevel: 0.3,
        heard: 'hai',
        heardId: 2,
        speakLevel: 0,
        activity: '',
        reply: 'r',
        log: ['a'],
        lanPeers: ['laptop'],
        signedOut: false,
      ),
    );
    expect(v.userVoice, true);
    expect(v.aiHint, 'Asisten mati: GROQ_API_KEY');
    expect(v.notice, '');
    expect(v.heardId, 2);
  });

  test('desktop view maps', () {
    final v = SoraView.fromDesktop(_ui(micVoice: 0.6, aiMissing: ['A'], notice: 'n'));
    expect(v.userVoice, true); // RNNoise says voice, as the desktop home gated it
    expect(v.aiHint, 'Asisten mati: isi A di /x/.env');
    expect(v.ear, true);
    expect(v.signedOut, false);
    expect(v.notice, 'n');
    expect(SoraView.fromDesktop(_ui(micVoice: 0.4, micSpeaking: true)).userVoice, false);
  });
}
