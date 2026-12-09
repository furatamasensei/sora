// The one seam between the shared UI and the platform: an `Engine` turns its platform's own view (the voice loop's
// on a phone) into one `SoraView` and takes the UI's commands. Every page draws from an Engine; nothing above it asks
// which platform it is on.
import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'package:sora/features/chat/data/chat_bridge.dart';
import 'package:sora/ui/voice/voice_ring.dart' show VoiceRingState;

import 'capability.dart';
import 'device_status.dart';
import 'sora_view.dart';

export 'capability.dart';
export 'device_status.dart';
export 'sora_view.dart';

abstract class Engine extends ChangeNotifier {
  SoraView? _view;
  DateTime _spoke = DateTime(0);
  bool _showHeard = false;
  Timer? _hideHeard;

  SoraView? get view => _view;

  /// The transcript shows: new words or a voice bring it up, it fades 4 s into silence.
  bool get showHeard => _showHeard;

  /// A new snapshot from Rust (~10×/s).
  @protected
  /// [levelsOnly]: the snapshot differs from the last only in its audio levels. Those are pulled every frame
  /// (micLevel, voiceLevel), so listeners aren't told: the hub sends ~10 snapshots/s, and rebuilding every page
  /// reading the engine for each kept the idle app busy (measured: ~11 builds/s at idle).
  void publish(SoraView v, {bool levelsOnly = false}) {
    if (v.speakLevel > 0.02) _spoke = DateTime.now();
    final old = _view;
    final changed = v.heard.isNotEmpty && (old == null || v.heard != old.heard || v.heardId != old.heardId);
    final wasShowing = _showHeard;
    if (changed || (_showHeard && v.userVoice)) {
      _showHeard = true;
      _hideHeard?.cancel();
      _hideHeard = Timer(const Duration(seconds: 4), () {
        _showHeard = false;
        notifyListeners();
      });
    }
    _view = v;
    if (levelsOnly && !changed && wasShowing == _showHeard && speaking == _toldSpeaking) return;
    _toldSpeaking = speaking;
    notifyListeners();
  }

  bool _toldSpeaking = false;

  /// Her reply is audible, or was within 0.8 s (through the pauses between words).
  bool get speaking => DateTime.now().difference(_spoke) < const Duration(milliseconds: 800);

  /// Sora listens to the user: after the wake word, or while recording the owner's voice. Otherwise the ring and
  /// glow ignore the mic, so they don't look like they're always listening.
  bool get addressed => _view != null && (_view!.listen == 'awake' || _view!.enrollStep > 0);

  /// The user's voice alone, for the glow at the bottom edge.
  double micLevel() => addressed && (_view?.userVoice ?? false) ? _view!.micLevel : 0.0;

  /// Raw live microphone loudness (0..1) while Sora is listening, for the composer's real-time sound wave.
  double liveMicLevel() => addressed ? (_view?.micLevel ?? 0.0) : 0.0;

  /// What the ring moves with: the user's voice, or the reply at half strength (full TTS level bent the ring into
  /// spasms).
  double voiceLevel() => (micLevel() > 0.5 * (_view?.speakLevel ?? 0)) ? micLevel() : 0.5 * (_view?.speakLevel ?? 0);

  /// Thinking, using a tool, or her reply still playing.
  bool get working => _view?.listen == 'busy' || speaking;

  VoiceRingState get ringState => switch (_view?.listen) {
    _ when speaking => VoiceRingState.speaking,
    'awake' => VoiceRingState.listening,
    // 'checking' (is it the wake word?) stays idle: every passing voice flicked the ring into processing and back
    'busy' => VoiceRingState.processing,
    _ => VoiceRingState.idle,
  };

  /// HP, Komputer, in that order.
  List<DeviceStatus> get devices;

  /// Every capability this device could have, checked (never assumed), in the order they are explained.
  List<Capability> get capabilities;

  /// Granted (or needing no grant) by name, for the capabilities that are there.
  Map<String, bool> get permissions => {
    for (final c in capabilities)
      if (c.state != CapState.absent) c.id: c.state != CapState.needsPermission && c.state != CapState.denied,
  };

  /// The permissions still to ask for, in onboarding order (hardware that isn't there is never asked about).
  /// Google Calendar is not among them: it is an integration, connected from the Integrations page when wanted.
  List<String> get setupSteps => [for (final e in permissions.entries) if (!e.value && e.key != 'Kalender') e.key];

  /// Permissions the device cannot work without (no "Lewati" in onboarding); empty where the OS prompts on use.
  Set<String> get requiredPermissions => const {};

  /// Required permissions that are currently missing (used to gate sign-in/launch into onboarding).
  List<String> get missingRequiredPermissions => [
    for (final k in setupSteps)
      if (requiredPermissions.contains(k)) k,
  ];
  Future<void> refreshPermissions();
  Future<void> grant(String name);

  /// Onboarding starts Sora itself at its voice step: a permission granted earlier must not start it first.
  bool holdStart = false;

  /// Why Sora can't start yet, for the home page ('' = nothing missing).
  String get blocked;

  /// Why the owner's voice can't be recorded on this device now ('' = it can): no mic, or no assistant. The
  /// onboarding then explains and moves on instead of waiting for a recording that never comes.
  String get voiceBlocked => '';

  /// Pushes the app's permission page for [keys] and answers what the user picked; set once by the app, which owns
  /// the route. Null: no page can be opened.
  Future<bool?> Function(List<String> keys)? askPage;

  /// Opens the chat page for a foreground wake word; returns false when the app is not ready (e.g. login/onboarding).
  bool Function()? openChat;

  /// Opens the full-screen live camera page; returns false when the app is not ready.
  bool Function()? openCamera;

  /// Registers or clears a live camera frame capture callback for voice/typed turns.
  void setCameraCapture(Future<Attachment?> Function()? fn) {}

  /// Sends a typed question through the active voice loop (capturing a live camera frame if registered).
  void askTyped(String text) {}

  /// Asks for every permission in [keys] the action needs, with the explanation page first; true when all are
  /// granted. A computer asks itself, so there is nothing to do here.
  Future<bool> ensure(List<String> keys) async => true;

  /// Whether the OS will never show its dialog for [name] again (refused for good): the page offers Settings instead.
  Future<bool> deniedForGood(String name) async => false;

  /// Asks for the mic at the moment voice needs it (not before); whether Sora can listen now.
  Future<bool> ensureMic() => ensure(const ['Mikrofon']);

  /// A live voice session ended without the user asking: 'unavailable' (it never started) or 'ended' (it stopped
  /// mid-talk). The chat says so; only the browser has such a session.
  Stream<String> get voiceEnds => const Stream.empty();

  /// Starts Sora with the signed-in session; once.
  Future<void> start(String session);
  bool get started;

  /// Signed in again: the new session for every AI call.
  void session(String token);

  void startEnroll();
  void forgetVoice();
  void setThreshold(double v);
  void setSpeak(bool on);
  void setHandsFree(bool on) {}

  /// The owner's voiceprint from the account (`Voiceprint::to_json`): used instead of recording it here.
  void setVoiceprint(String json);

  /// An onboarding clip in Sora's voice (24 kHz mono PCM16); empty = stop.
  void play(Uint8List pcm);
  void clearNotice();

  List<SettingsSection> get extraSettings;
}
