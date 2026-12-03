import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:universal_ble/universal_ble.dart' show AvailabilityState;
import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/features/assistant/engine/sora_view_native.dart';
import 'package:sora/features/assistant/engine/engine_texts.dart';
import 'package:sora/l10n/l10n.dart';
import 'package:sora/features/assistant/engine/desktop_engine.dart'
    show desktopCapabilities, desktopLevelsOnly, desktopVoiceBlocker;
import 'package:sora/features/assistant/engine/phone_engine.dart' show phoneCapabilities;
import 'package:sora/features/glasses/data/pair_feed.dart';
import 'package:sora/src/bindings/bindings.dart';

class _FakeEngine extends Engine {
  void push(SoraView v, {bool levelsOnly = false}) => publish(v, levelsOnly: levelsOnly);

  @override
  List<DeviceStatus> get devices => const [];
  @override
  PairFeed? get pairFeed => null;
  @override
  List<Capability> get capabilities => const [];
  @override
  Future<void> refreshPermissions() async {}
  @override
  Future<void> grant(String name) async {}
  @override
  String get blocked => '';
  @override
  bool get glassesListening => false;
  @override
  Future<void> start(String session) async {}
  @override
  bool get started => true;
  @override
  void session(String token) {}
  @override
  String get linkText => '';
  @override
  void startEnroll() {}
  @override
  void forgetVoice() {}
  @override
  void setThreshold(double v) {}
  @override
  void setSpeak(bool on) {}
  @override
  void setVoiceprint(String json) {}
  @override
  void play(Uint8List pcm) {}
  @override
  void clearNotice() {}
  @override
  List<SettingsSection> get extraSettings => const [];
}

UiView _ui({
  double micVoice = 0,
  bool micSpeaking = false,
  List<String> aiMissing = const [],
  String notice = '',
  List<String> mics = const [],
  List<String> cameras = const [],
}) => UiView(
  mics: mics,
  speakers: const [],
  cameras: cameras,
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
  micDead: '',
  micOffer: '',
);

void main() {
  // The engine's texts follow a language, not a widget: Indonesian, as the rest of the tests assert.
  setUp(() => engineTexts = lookupAppLocalizations(const Locale('id')));

  test('phone view maps', () {
    final v = soraViewFromPhone(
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
        enrollError: 'failed',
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
    expect(v.enrollErrorText, contains('server'), reason: 'a take that never reached STT is said on screen');
  });

  test('desktop view maps', () {
    final v = soraViewFromDesktop(_ui(micVoice: 0.6, aiMissing: ['A'], notice: 'n'));
    expect(v.userVoice, true); // RNNoise says voice, as the desktop home gated it
    expect(v.aiHint, 'Asisten mati: isi A di /x/.env');
    expect(v.ear, true);
    expect(v.signedOut, false);
    expect(v.notice, 'n');
    expect(soraViewFromDesktop(_ui(micVoice: 0.4, micSpeaking: true)).userVoice, false);
  });

  test('desktop_capabilities_from_view', () {
    final c = {for (final x in desktopCapabilities(_ui(), AvailabilityState.unsupported)) x.id: x.state};
    expect(c['Mikrofon'], CapState.absent);
    expect(c['Speaker'], CapState.absent);
    expect(c.containsKey('Kamera'), false); // the webcam is found when Sora asks for a photo, not polled
    expect(c['Bluetooth'], CapState.absent);
    final on = {for (final x in desktopCapabilities(_ui(mics: ['default']), AvailabilityState.poweredOff)) x.id: x.state};
    expect(on['Mikrofon'], CapState.ready);
    expect(on['Bluetooth'], CapState.off);
    expect(desktopCapabilities(null, AvailabilityState.unknown).map((x) => x.id), contains('Mikrofon'));
  });

  test('phone_capabilities_from_permissions', () {
    final c = {
      for (final x in phoneCapabilities({'Mikrofon': true, 'Bluetooth': false, 'Kontak': false}, AvailabilityState.poweredOff))
        x.id: x.state,
    };
    expect(c['Mikrofon'], CapState.ready);
    expect(c['Bluetooth'], CapState.needsPermission); // not granted yet: the permission comes first
    expect(c['Kontak'], CapState.needsPermission);
    final granted = {for (final x in phoneCapabilities({'Bluetooth': true}, AvailabilityState.poweredOff)) x.id: x.state};
    expect(granted['Bluetooth'], CapState.off);
  });

  test('desktop_voice_step_needs_mic_and_assistant', () {
    expect(desktopVoiceBlocker(_ui(mics: ['default'])), '');
    expect(desktopVoiceBlocker(_ui()), contains('mikrofon'));
    expect(desktopVoiceBlocker(_ui(mics: ['default'], aiMissing: ['GROQ_API_KEY'])), contains('GROQ_API_KEY'));
    expect(desktopVoiceBlocker(null), isNotEmpty); // the hub hasn't spoken yet: don't wait on it forever
  });

  test('a snapshot that changes only audio levels updates the levels without notifying', () {
    final a = _ui();
    expect(desktopLevelsOnly(a, null), false);
    expect(desktopLevelsOnly(a.copyWith(micLevel: 0.9, micRms: 0.3, wave: const [0.1], speakLevel: 0.4), a), true);
    expect(desktopLevelsOnly(a.copyWith(micVoice: 0.4), a), true);
    expect(desktopLevelsOnly(a.copyWith(micVoice: 0.6), a), false, reason: 'the voice flag flips');
    expect(desktopLevelsOnly(a.copyWith(notice: 'x'), a), false);
    expect(desktopLevelsOnly(a.copyWith(mics: const ['m']), a), false);

    final e = _FakeEngine();
    var told = 0;
    e.addListener(() => told++);
    final v = soraViewFromDesktop(a);
    e.push(v);
    expect(told, 1);
    e.push(soraViewFromDesktop(a.copyWith(micLevel: 0.7)), levelsOnly: true);
    expect(told, 1);
    expect(e.liveMicLevel(), 0.0); // idle: not listening
    expect(e.view!.micLevel, closeTo(0.7, 1e-6), reason: 'the level is still pulled fresh');
    // Sora's voice starting is told once (speaking flips), its level after that isn't
    e.push(soraViewFromDesktop(a.copyWith(speakLevel: 0.5)), levelsOnly: true);
    expect(told, 2);
    e.push(soraViewFromDesktop(a.copyWith(speakLevel: 0.6)), levelsOnly: true);
    expect(told, 2);
  });

  test('liveMicLevel reflects raw mic loudness while listening even before VAD triggers', () {
    final e = _FakeEngine();
    SoraView view(String listen, double mic, {bool userVoice = false}) => SoraView(
      listen: listen,
      heard: '',
      heardId: 0,
      speakLevel: 0,
      micLevel: mic,
      userVoice: userVoice,
      ear: listen == 'awake',
      enrollStep: 0,
      enrollTotal: 3,
      enrollLine: '',
      aiMissing: const [],
      aiHint: '',
      activity: '',
      reply: '',
      voice: 0.4,
      wake: 'sora',
      providers: '',
      hasTts: true,
      speak: true,
      log: const [],
      notice: '',
      signedOut: false,
    );

    expect(e.liveMicLevel(), 0.0);
    e.push(view('awake', 0.45, userVoice: false));
    expect(e.liveMicLevel(), 0.45);
    expect(e.micLevel(), 0.0, reason: 'existing micLevel stays VAD-gated');

    e.push(view('busy', 0.6, userVoice: true));
    expect(e.liveMicLevel(), 0.0);

    e.push(view('idle', 0.5, userVoice: true));
    expect(e.liveMicLevel(), 0.0);
  });
}
