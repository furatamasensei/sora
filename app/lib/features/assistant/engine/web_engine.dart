import 'dart:async';
import 'dart:typed_data';

import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/features/assistant/engine/live_client.dart';
import 'package:sora/features/assistant/engine/live_events.dart';
import 'package:sora/features/assistant/engine/live_web.dart' show askMic;
import 'package:sora/features/settings/data/settings_sync_repository.dart';

/// Sora in a browser tab: voice only as the chat's live voice mode (`live_web.dart`), no wake word and no devices,
/// and her brain runs on the server (the chat's transport posts the turn, see `features/chat/data/chat_transport_server.dart`).
/// The page reads the same engine as every other platform, so it draws the same screens.
class WebEngine extends Engine {
  WebEngine({required SettingsSyncRepository settings}) : _settings = settings {
    // the orb idles from the first frame: nothing loads, nothing shifts
    _show();
    liveClient.events.listen(_live);
  }

  final _ends = StreamController<String>.broadcast();

  // what the orb shows of the live session: 'awake' while it listens, 'busy' during a tool call
  String _listen = 'idle', _heard = '', _activity = '';
  int _heardId = 0;
  double _mic = 0, _speak = 0;
  bool _heardTurn = false;

  void _show({bool levels = false}) => publish(
    SoraView(
      listen: _listen,
      heard: _heard,
      heardId: _heardId,
      speakLevel: _speak,
      micLevel: _mic,
      userVoice: _mic > 0.1,
      enrollStep: 0,
      enrollTotal: 0,
      enrollLine: '',
      aiMissing: const [],
      aiHint: '',
      activity: _activity,
      reply: '',
      voice: -1,
      wake: '',
      providers: '',
      hasTts: false,
      speak: false,
      log: const [],
      notice: '',
      signedOut: false,
    ),
    levelsOnly: levels,
  );

  void _live(LiveEvent e) {
    switch (e) {
      case LiveReady():
        _listen = 'awake';
      case LiveHeard(:final text):
        // fragments of one sentence; the first after her answer starts a new one
        _heard = _heardTurn ? '$_heard$text' : text;
        if (!_heardTurn) _heardId++;
        _heardTurn = true;
      case LiveSaid() || LiveTurnDone() || LiveInterrupted():
        _heardTurn = false;
      case LiveMic(:final level):
        _mic = level;
        return _show(levels: true);
      case LiveSpeak(:final level):
        _speak = level;
        return _show(levels: true);
      case LiveWorking(:final on):
        _listen = on ? 'busy' : 'awake';
        _activity = on ? 'activity.working' : '';
      case LiveClosed(:final reason):
        _listen = 'idle';
        _mic = _speak = 0;
        _activity = '';
        // '' = the user ended it: nothing to tell
        if (reason.isNotEmpty) _ends.add(reason == 'unavailable' ? 'unavailable' : 'ended');
      default:
        return;
    }
    _show();
  }

  @override
  Stream<String> get voiceEnds => _ends.stream;

  /// Voice mode needs the microphone: the browser's own prompt.
  @override
  Future<bool> ensureMic() => askMic();

  final SettingsSyncRepository _settings;
  bool _started = false;

  /// Nothing is displayed on a page: there is no phone and no computer behind it.
  @override
  List<DeviceStatus> get devices => const [];

  /// A browser asks for no permission: there is no mic and no notifications to grant.
  @override
  List<Capability> get capabilities => const [];

  @override
  Future<void> refreshPermissions() async {}

  @override
  Future<void> grant(String name) async {}

  @override
  String get blocked => '';

  @override
  String get voiceBlocked => '';

  /// Nothing to start but the session the chat calls with.
  @override
  Future<void> start(String session) async {
    _started = true;
    notifyListeners();
  }

  @override
  bool get started => _started;

  @override
  void session(String token) {
    // the session reaches the server through ApiClient, which reads it from the same store
    notifyListeners();
  }

  @override
  void startEnroll() {}

  @override
  void forgetVoice() {}

  @override
  void setThreshold(double v) {}

  @override
  void setSpeak(bool on) => _settings.push({'speak': on});

  @override
  void setVoiceprint(String json) {}

  @override
  void play(Uint8List pcm) {}

  @override
  void clearNotice() {}

  /// The computer's own settings sections (the hub, the board) have nothing to show in a browser.
  @override
  List<SettingsSection> get extraSettings => const [];
}