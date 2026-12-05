// Voice mode in a browser tab: one Gemini Live session over a websocket, the microphone through an AudioWorklet
// (web/live-worklet.js) and her voice through a 24 kHz AudioContext (specs/034-gemini-live-voice/research.md).
// Web only: imported by the web engine and the web chat transport, never by the io builds.
import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:web/web.dart' as web;

import 'package:sora/core/network/api_client.dart';
import 'package:sora/features/assistant/data/live_token.dart';

import 'live_events.dart';

const _endpoint =
    'wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContentConstrained';

JSAny get _micConstraints => <String, Object>{'echoCancellation': true, 'noiseSuppression': true}.jsify()!;

/// Asks the browser for the microphone and lets it go at once: whether voice mode can listen.
Future<bool> askMic() async {
  try {
    final s = await web.window.navigator.mediaDevices.getUserMedia(web.MediaStreamConstraints(audio: _micConstraints)).toDart;
    for (final t in s.getTracks().toDart) {
      t.stop();
    }
    return true;
  } catch (_) {
    return false;
  }
}

/// The tab's one voice session, shared by the engine (orb, levels) and the chat (transcripts).
final liveWeb = LiveWeb();

class LiveWeb {
  final _events = StreamController<LiveEvent>.broadcast();

  /// Everything the session reports, `LiveClosed` last when it ended on its own.
  Stream<LiveEvent> get events => _events.stream;

  _Session? _s;

  /// The session hears the mic itself: the ordinary voice loop pauses while this is true.
  bool get active => _s != null;

  Future<void> start(ApiClient? api) async {
    if (_s != null) return;
    if (api == null) {
      _events.add(const LiveClosed('unavailable'));
      return;
    }
    late final _Session s;
    s = _Session(
      api,
      emit: _events.add,
      ended: (reason) {
        if (_s == s) _s = null;
        _events.add(LiveClosed(reason));
      },
    );
    _s = s;
    await s.run();
  }

  /// The user ended voice mode: everything is released; the listeners hear a `LiveClosed` with no reason.
  void stop() {
    final s = _s;
    if (s == null) return;
    _s = null;
    s.dispose();
    _events.add(const LiveClosed(''));
  }
}

class _Session {
  _Session(this._api, {required this.emit, required this.ended});
  final ApiClient _api;
  final void Function(LiveEvent) emit;
  final void Function(String reason) ended;

  bool _disposed = false;
  bool _ready = false;
  int _calls = 0;
  double _next = 0; // when the queued speech ends, on the playback clock
  final _sources = <web.AudioBufferSourceNode>[];
  Timer? _quiet;
  web.MediaStream? _stream;
  web.AudioContext? _mic, _play;
  web.WebSocket? _ws;

  int get _tz => DateTime.now().timeZoneOffset.inSeconds; // seconds east of UTC (the server's local_stamp)

  Future<void> run() async {
    try {
      // both contexts start while the tap that began voice mode still counts, or the browser keeps them suspended
      final mic = _mic = web.AudioContext();
      final play = _play = web.AudioContext(web.AudioContextOptions(sampleRate: 24000));
      unawaited(mic.resume().toDart);
      unawaited(play.resume().toDart);
      final (ticket, why) = await fetchLiveTicket(_api, _tz);
      if (_disposed) return _release();
      if (ticket == null) {
        debugPrint('voice ticket refused: $why');
        return _fail('unavailable');
      }
      final stream = _stream = await web.window.navigator.mediaDevices.getUserMedia(web.MediaStreamConstraints(audio: _micConstraints)).toDart;
      await mic.audioWorklet.addModule('live-worklet.js').toDart;
      if (_disposed) return _release();
      final node = web.AudioWorkletNode(mic, 'live-capture');
      node.port.onmessage = ((web.MessageEvent e) => _frame(e.data as JSObject)).toJS;
      final mute = mic.createGain()..gain.value = 0; // a node nobody listens to may not be pulled
      mic.createMediaStreamSource(stream).connect(node);
      node.connect(mute);
      mute.connect(mic.destination);
      final ws = _ws = web.WebSocket('$_endpoint?access_token=${Uri.encodeQueryComponent(ticket.token)}');
      ws.binaryType = 'arraybuffer'; // Google sends its JSON as binary frames
      ws.onopen = ((web.Event _) => ws.send(setupMsg(ticket.model).toJS)).toJS;
      ws.onmessage = ((web.MessageEvent e) => _message(e.data)).toJS;
      ws.onclose = ((web.CloseEvent e) => _fail(e.reason.isEmpty ? 'closed ${e.code}' : e.reason)).toJS;
      ws.onerror = ((web.Event _) => _fail('socket error')).toJS;
    } catch (e) {
      debugPrint('voice start failed: $e');
      _fail('$e');
    }
  }

  /// The session ended without the user asking.
  void _fail(String reason) {
    if (_disposed) return;
    dispose();
    ended(reason);
  }

  void dispose() {
    _disposed = true;
    _release();
  }

  void _release() {
    _quiet?.cancel();
    for (final s in _sources) {
      try {
        s.stop();
      } catch (_) {}
    }
    _sources.clear();
    final ws = _ws;
    _ws = null;
    try {
      ws?.close();
    } catch (_) {}
    final stream = _stream;
    _stream = null;
    if (stream != null) {
      for (final t in stream.getTracks().toDart) {
        t.stop();
      }
    }
    for (final c in [_mic, _play]) {
      if (c != null) unawaited(c.close().toDart.catchError((Object _) => null));
    }
    _mic = _play = null;
  }

  void _frame(JSObject d) {
    final ws = _ws;
    if (!_ready || ws == null || ws.readyState != 1) return;
    ws.send(audioMsg((d['pcm'] as JSInt16Array).toDart).toJS);
    emit(LiveMic(math.min(1.0, (d['level'] as JSNumber).toDartDouble * 4)));
  }

  void _message(JSAny? data) {
    final String text;
    if (data.isA<JSString>()) {
      text = (data as JSString).toDart;
    } else if (data.isA<JSArrayBuffer>()) {
      text = utf8.decode((data as JSArrayBuffer).toDart.asUint8List());
    } else {
      return;
    }
    for (final e in parseLiveMessage(text)) {
      if (_disposed) return;
      switch (e) {
        case LiveReady():
          _ready = true;
          emit(e);
        case LiveAudio(:final pcm):
          _enqueue(pcm);
        case LiveInterrupted():
          _stopSpeech();
          emit(e);
        case LiveToolCall():
          emit(e);
          unawaited(_tool(e));
        case LiveClosed(:final reason):
          _fail(reason);
        default:
          emit(e);
      }
    }
  }

  /// Her voice queued back to back, so the chunks play without gaps.
  void _enqueue(Int16List pcm) {
    final play = _play;
    if (play == null || pcm.isEmpty) return;
    final f = Float32List(pcm.length);
    var sq = 0.0;
    for (var i = 0; i < pcm.length; i++) {
      f[i] = pcm[i] / 32768;
      sq += f[i] * f[i];
    }
    final buf = play.createBuffer(1, pcm.length, 24000)..copyToChannel(f.toJS, 0);
    final src = play.createBufferSource()..buffer = buf;
    src.connect(play.destination);
    src.onended = ((web.Event _) => _sources.remove(src)).toJS;
    final at = math.max(_next, play.currentTime + 0.02);
    src.start(at);
    _next = at + pcm.length / 24000;
    _sources.add(src);
    emit(LiveSpeak(math.min(1.0, math.sqrt(sq / pcm.length) * 3)));
    _quiet?.cancel();
    _quiet = Timer(Duration(milliseconds: ((_next - play.currentTime) * 1000).ceil()), () => emit(const LiveSpeak(0)));
  }

  /// The user spoke over her: what was queued is dropped.
  void _stopSpeech() {
    for (final s in _sources.toList()) {
      try {
        s.stop();
      } catch (_) {}
    }
    _sources.clear();
    _next = 0;
    _quiet?.cancel();
    emit(const LiveSpeak(0));
  }

  Future<void> _tool(LiveToolCall c) async {
    _calls++;
    emit(const LiveWorking(true));
    var result = 'ERROR: the tool failed';
    try {
      final r = await _api.send('POST', '/voice/tool', body: {'name': c.name, 'args': c.args, 'tz': _tz});
      final d = r.data;
      if (r.ok && d is Map && d['result'] is String) result = d['result'] as String;
    } catch (_) {}
    if (_disposed) return;
    _ws?.send(toolResponseMsg(c.id, c.name, result).toJS);
    if (--_calls == 0) emit(const LiveWorking(false));
  }
}
