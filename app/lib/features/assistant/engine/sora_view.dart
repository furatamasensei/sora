import 'package:material_ui/material_ui.dart';

import 'engine_texts.dart';

/// What the home page, onboarding and settings show of Sora, the same on every platform.
@immutable
class SoraView {
  const SoraView({
    required this.listen,
    required this.heard,
    required this.heardId,
    required this.speakLevel,
    required this.micLevel,
    required this.userVoice,
    required this.ear,
    required this.enrollStep,
    required this.enrollTotal,
    required this.enrollLine,
    this.enrollError = '',
    required this.aiMissing,
    required this.aiHint,
    required this.activity,
    required this.reply,
    required this.voice,
    required this.wake,
    required this.providers,
    required this.hasTts,
    required this.speak,
    required this.log,
    required this.notice,
    required this.signedOut,
  });

  /// idle / checking / awake / busy.
  final String listen;
  final String heard;
  final int heardId;
  final double speakLevel, micLevel;

  /// The user's voice is heard right now (the glow rises with it).
  final bool userVoice;

  /// This device's own mic is open.
  final bool ear;
  final int enrollStep, enrollTotal;
  final String enrollLine;

  /// The last voice-setup take didn't count: '', 'mismatch' or 'failed' (phone only so far).
  final String enrollError;

  /// [enrollError] as the sentence the voice setup shows ('' = none).
  String get enrollErrorText => switch (enrollError) {
    'mismatch' => engineTexts.enrollErrorMismatch,
    'failed' => engineTexts.enrollErrorFailed,
    _ => '',
  };
  final List<String> aiMissing;

  /// The whole sentence the home page shows while `aiMissing` isn't empty.
  final String aiHint;
  final String activity, reply;

  /// Owner voiceprint threshold, negative = not recorded.
  final double voice;
  final String wake, providers;
  final bool hasTts, speak;
  final List<String> log;
  final String notice;

  /// The server refused the session: sign in again.
  final bool signedOut;
}
