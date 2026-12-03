// Sora's own view as each native platform reports it. Kept apart from `sora_view.dart` so the shared view (and the
// web build) never imports the Rust bindings.
import 'package:sora/src/bindings/bindings.dart';

import 'engine_texts.dart';
import 'sora_view.dart';

SoraView soraViewFromPhone(PhoneView v) => SoraView(
  listen: v.listen,
  heard: v.heard,
  heardId: v.heardId,
  speakLevel: v.speakLevel,
  micLevel: v.micLevel,
  userVoice: v.micSpeaking,
  ear: v.ear,
  enrollStep: v.enrollStep,
  enrollTotal: v.enrollTotal,
  enrollLine: v.enrollLine,
  enrollError: v.enrollError,
  aiMissing: v.aiMissing,
  aiHint: engineTexts.engineAiMissingPhone(v.aiMissing.join(', ')),
  activity: v.activity,
  reply: v.reply,
  voice: v.voice,
  wake: v.wake,
  providers: v.providers,
  hasTts: v.hasTts,
  speak: v.speak,
  log: v.log,
  notice: '',
  signedOut: v.signedOut,
);

SoraView soraViewFromDesktop(UiView v) => SoraView(
  listen: v.listen,
  heard: v.heard,
  heardId: v.heardId,
  speakLevel: v.speakLevel,
  micLevel: v.micLevel,
  // RNNoise's voice probability: the laptop mic hears keyboards and fans too
  userVoice: v.micVoice > 0.5,
  ear: true,
  enrollStep: v.enrollStep,
  enrollTotal: v.enrollTotal,
  enrollLine: v.enrollLine,
  aiMissing: v.aiMissing,
  aiHint: engineTexts.engineAiMissingDesktop(v.aiMissing.join(', '), v.envPath),
  activity: v.activity,
  reply: v.reply,
  voice: v.voice,
  wake: v.wake,
  providers: v.providers,
  hasTts: v.hasTts,
  speak: v.speak,
  log: v.log,
  notice: v.notice,
  signedOut: false,
);