// The one seam between the shared UI and the platform: an `Engine` turns its platform's Rust signals (PhoneView on
// Android, UiView on a computer) into one `SoraView` and takes the UI's commands. Every page draws from an Engine;
// nothing above it asks which platform it is on.
import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'glasses.dart' show PairFeed;
import 'src/bindings/bindings.dart';
import 'voice_ring.dart' show VoiceRingState;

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

  factory SoraView.fromPhone(PhoneView v) => SoraView(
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
    aiMissing: v.aiMissing,
    aiHint: 'Asisten mati: ${v.aiMissing.join(', ')}',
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

  factory SoraView.fromDesktop(UiView v) => SoraView(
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
    aiHint: 'Asisten mati: isi ${v.aiMissing.join(', ')} di ${v.envPath}',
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
}

/// Where one capability (a piece of hardware, or what the OS lets Sora use) stands on this device.
enum CapState {
  /// The hardware isn't there (a desktop without a webcam): nothing to ask for.
  absent,

  /// There but switched off (Bluetooth off).
  off,
  needsPermission,
  denied,
  ready,
}

@immutable
class Capability {
  const Capability(this.name, this.state, this.why);
  final String name;
  final CapState state;

  /// What Sora uses it for.
  final String why;
}

/// What Sora uses each capability for (the onboarding text, and the devices & permissions page).
const capabilityWhy = {
  'Mikrofon': 'Mendengar panggilan "Sora" dan perintahmu.',
  'Speaker': 'Membacakan jawaban Sora.',
  'Kamera': 'Melihat yang kamu tunjukkan saat kacamata tidak tersambung.',
  'Bluetooth': 'Tersambung ke kacamata.',
  'Lokasi': 'Mencari tempat terdekat dan memandu jalan.',
  'Notifikasi app': 'Menampilkan bahwa Sora sedang aktif di latar belakang.',
  'Baca notifikasi (pesan)': 'Membacakan pesan yang masuk saat kamu minta.',
  'Kontak': 'Menemukan orang yang kamu sebut untuk ditelepon atau dikirimi pesan.',
  'Telepon': 'Menelepon saat kamu minta.',
  'Kalender': 'Mengatur agenda Google Calendar-mu dari HP, laptop, atau kacamata.',
  'Tampil di atas app lain': 'Membuka Maps, musik, atau telepon saat HP di saku.',
};

/// A capability from whether the hardware is there and whether it may be used.
Capability capability(String name, {bool present = true, bool on = true, bool? granted}) => Capability(
  name,
  !present
      ? CapState.absent
      : granted == false
      ? CapState.needsPermission
      : !on
      ? CapState.off
      : CapState.ready,
  capabilityWhy[name] ?? '',
);

/// One device in the row at the bottom of the home page.
@immutable
class DeviceStatus {
  const DeviceStatus({required this.icon, required this.label, required this.on, this.detail});
  final IconData icon;
  final String label;
  final bool on;
  final String? detail;
}

/// A platform's own part of the settings page, after the shared sections.
@immutable
class SettingsSection {
  const SettingsSection(this.title, this.build);
  final String title;

  /// The section's rows; rebuilt whenever the engine notifies.
  final WidgetBuilder build;
}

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
  void publish(SoraView v) {
    if (v.speakLevel > 0.02) _spoke = DateTime.now();
    final old = _view;
    final changed = v.heard.isNotEmpty && (old == null || v.heard != old.heard || v.heardId != old.heardId);
    if (changed || (_showHeard && v.userVoice)) {
      _showHeard = true;
      _hideHeard?.cancel();
      _hideHeard = Timer(const Duration(seconds: 4), () {
        _showHeard = false;
        notifyListeners();
      });
    }
    _view = v;
    notifyListeners();
  }

  /// Her reply is audible, or was within 0.8 s (through the pauses between words).
  bool get speaking => DateTime.now().difference(_spoke) < const Duration(milliseconds: 800);

  /// Sora listens to the user: after the wake word, or while recording the owner's voice. Otherwise the ring and
  /// glow ignore the mic, so they don't look like they're always listening.
  bool get addressed => _view != null && (_view!.listen == 'awake' || _view!.enrollStep > 0);

  /// The user's voice alone, for the glow at the bottom edge.
  double micLevel() => addressed && (_view?.userVoice ?? false) ? _view!.micLevel : 0.0;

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

  /// HP, Komputer, Kacamata, in that order.
  List<DeviceStatus> get devices;

  /// The unpaired glasses for the pairing page (null: no way to hear them, e.g. Bluetooth off).
  PairFeed? get pairFeed;

  /// Every capability this device could have, checked (never assumed), in the order they are explained.
  List<Capability> get capabilities;

  /// Granted (or needing no grant) by name, for the capabilities that are there.
  Map<String, bool> get permissions => {
    for (final c in capabilities)
      if (c.state != CapState.absent) c.name: c.state != CapState.needsPermission && c.state != CapState.denied,
  };

  /// The permissions still to ask for, in onboarding order (hardware that isn't there is never asked about).
  List<String> get setupSteps => [for (final e in permissions.entries) if (!e.value) e.key];
  Future<void> refreshPermissions();
  Future<void> grant(String name);

  /// Onboarding starts Sora itself at its voice step: a permission granted earlier must not start it first.
  bool holdStart = false;

  /// Why Sora can't start yet, for the home page ('' = nothing missing).
  String get blocked;

  /// Why the owner's voice can't be recorded on this device now ('' = it can): no mic, or no assistant. The
  /// onboarding then explains and moves on instead of waiting for a recording that never comes.
  String get voiceBlocked => '';

  /// The glasses hear for this device right now (its own mic is closed meanwhile).
  bool get glassesListening;

  /// Starts Sora (and the link to the glasses) with the signed-in session; once.
  Future<void> start(String session);
  bool get started;

  /// Signed in again: the new session for every AI call.
  void session(String token);

  /// The link to the glasses, for the settings page's "Kacamata" section.
  String get linkText;

  void startEnroll();
  void forgetVoice();
  void setThreshold(double v);
  void setSpeak(bool on);

  /// The owner's voiceprint from the account (`Voiceprint::to_json`): used instead of recording it here.
  void setVoiceprint(String json);

  /// An onboarding clip in Sora's voice (24 kHz mono PCM16); empty = stop.
  void play(Uint8List pcm);
  void clearNotice();

  List<SettingsSection> get extraSettings;
}
