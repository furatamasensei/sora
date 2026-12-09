// Sora's own view as the voice loop reports it. Kept apart from `sora_view.dart` so the shared view (and the web
// build) never imports the platform engine.
import 'sora_view.dart';
import 'voice_loop.dart';

SoraView soraViewFromVoice(VoiceView v) => SoraView(
  listen: v.listen,
  heard: v.heard,
  heardId: v.heardId,
  speakLevel: v.speakLevel,
  micLevel: v.micLevel,
  userVoice: v.micSpeaking,
  enrollStep: v.enrollStep,
  enrollTotal: v.enrollTotal,
  enrollLine: v.enrollLine,
  enrollError: v.enrollError,
  aiMissing: const [],
  // nothing missing on this device: the server holds every provider key (035-drop-rust)
  aiHint: '',
  activity: v.activity,
  reply: v.reply,
  voice: v.voice,
  wake: v.wake,
  providers: v.providers,
  hasTts: v.hasTts,
  speak: v.speak,
  handsFree: v.handsFree,
  log: v.log,
  notice: '',
  signedOut: v.signedOut,
);
