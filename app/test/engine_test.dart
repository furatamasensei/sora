import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/features/assistant/engine/engine_texts.dart';
import 'package:sora/features/assistant/engine/sora_view_native.dart';
import 'package:sora/features/assistant/engine/voice_loop.dart';
import 'package:sora/features/assistant/engine/phone_engine.dart'
    show phoneCapabilities;
import 'package:sora/l10n/l10n.dart';

class _FakeEngine extends Engine {
  void push(SoraView v, {bool levelsOnly = false}) =>
      publish(v, levelsOnly: levelsOnly);

  @override
  List<DeviceStatus> get devices => const [];
  @override
  List<Capability> get capabilities => const [];
  @override
  Future<void> refreshPermissions() async {}
  @override
  Future<void> grant(String name) async {}
  @override
  String get blocked => '';
  @override
  Future<void> start(String session) async {}
  @override
  bool get started => true;
  @override
  void session(String token) {}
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

SoraView sora({
  String listen = 'idle',
  double micLevel = 0,
  double speakLevel = 0,
  bool userVoice = false,
}) => SoraView(
  listen: listen,
  heard: '',
  heardId: 0,
  speakLevel: speakLevel,
  micLevel: micLevel,
  userVoice: userVoice,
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

void main() {
  // The engine's texts follow a language, not a widget: Indonesian, as the rest of the tests assert.
  setUp(() => engineTexts = lookupAppLocalizations(const Locale('id')));

  test('the voice view maps', () {
    final v = soraViewFromVoice(
      const VoiceView(
        listen: 'awake',
        wake: 'sora',
        providers: 'p',
        voice: 0.4,
        enrollStep: 0,
        enrollTotal: 3,
        enrollError: 'failed',
        micSpeaking: true,
        micLevel: 0.3,
        heard: 'hai',
        heardId: 2,
        reply: 'r',
        log: ['a'],
        lanPeers: ['laptop'],
      ),
    );
    expect(v.userVoice, isTrue);
    expect(v.aiHint, '');
    expect(v.notice, '');
    expect(v.heardId, 2);
    expect(
      v.enrollErrorText,
      contains('server'),
      reason: 'a take that never reached STT is said on screen',
    );
  });

  test('phone_capabilities_from_permissions', () {
    final c = {
      for (final x in phoneCapabilities({'Mikrofon': true, 'Kontak': false}))
        x.id: x.state,
    };
    expect(c['Mikrofon'], CapState.ready);
    expect(c['Kontak'], CapState.needsPermission);
    final granted = {
      for (final x in phoneCapabilities({'Kontak': true})) x.id: x.state,
    };
    expect(granted['Kontak'], CapState.ready);
  });

  test('a snapshot that changes only audio levels updates the levels without notifying', () {
    final e = _FakeEngine();
    var told = 0;
    e.addListener(() => told++);
    e.push(sora());
    expect(told, 1);
    e.push(sora(micLevel: 0.7), levelsOnly: true);
    expect(told, 1);
    expect(e.liveMicLevel(), 0.0); // idle: not listening
    expect(
      e.view!.micLevel,
      closeTo(0.7, 1e-6),
      reason: 'the level is still pulled fresh',
    );
    // Sora's voice starting is told once (speaking flips), its level after that isn't
    e.push(sora(speakLevel: 0.5), levelsOnly: true);
    expect(told, 2);
    e.push(sora(speakLevel: 0.6), levelsOnly: true);
    expect(told, 2);
  });

  test('liveMicLevel reflects raw mic loudness while listening even before VAD triggers', () {
    final e = _FakeEngine();
    expect(e.liveMicLevel(), 0.0);
    e.push(sora(listen: 'awake', micLevel: 0.45));
    expect(e.liveMicLevel(), 0.45);
    expect(e.micLevel(), 0.0, reason: 'existing micLevel stays VAD-gated');

    e.push(sora(listen: 'busy', micLevel: 0.6, userVoice: true));
    expect(e.liveMicLevel(), 0.0);

    e.push(sora(listen: 'idle', micLevel: 0.5, userVoice: true));
    expect(e.liveMicLevel(), 0.0);
  });
}
