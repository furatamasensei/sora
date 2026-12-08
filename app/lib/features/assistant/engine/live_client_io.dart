// Gemini Live voice on a phone or a computer: one websocket (web_socket_channel), the mic through `record`, her
// voice appended to one speaker buffer stream (a port of app/native/hub/src/actors/phone/live.rs and core/src/live.rs).
// A browser tab keeps its own audio (live_web.dart) behind the same `liveClient` (live_client_web.dart).
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:web_socket_channel/web_socket_channel.dart';

import 'package:sora/core/debug_log.dart';
import 'package:sora/core/network/api_client.dart';
import 'package:sora/features/assistant/data/live_token.dart';

import 'audio_io.dart';
import 'live_events.dart';

const _endpoint =
    'wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContentConstrained';

/// The device's one voice session, shared by the engine (orb, levels) and the chat (transcripts).
final liveClient = LiveClient();

class LiveClient {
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
  WebSocketChannel? _ws;
  final _mic = Mic();
  final _speaker = Speaker();
  StreamSubscription<Int16List>? _micSub;
  SpeakerStream? _out;

  int get _tz => DateTime.now().timeZoneOffset.inSeconds; // seconds east of UTC (the server's local_stamp)

  Future<void> run() async {
    try {
      final (ticket, why) = await fetchLiveTicket(_api, _tz);
      if (_disposed) return;
      if (ticket == null) {
        debugPrint('voice ticket refused: $why');
        return _fail('unavailable');
      }
      debugLog('ws', '→ connect $_endpoint');
      final ws = _ws = WebSocketChannel.connect(
        Uri.parse(
          '$_endpoint?access_token=${Uri.encodeQueryComponent(ticket.token)}',
        ),
      );
      await ws.ready;
      debugLog('ws', '← connected $_endpoint');
      if (_disposed) return;
      ws.sink.add(setupMsg(ticket.model));
      ws.stream.listen(
        _message,
        onError: (Object e) {
          debugLog('ws', '✗ $_endpoint ${debugShort(e)}');
          _fail('$e');
        },
        onDone: () {
          debugLog('ws', '← closed $_endpoint');
          _fail('closed');
        },
      );
      final frames = await _mic.open();
      if (_disposed) return;
      _micSub = frames.listen((f) {
        if (!_ready || _disposed) return;
        _ws?.sink.add(audioMsg(f));
        emit(LiveMic(levelOf(f)));
      });
    } catch (e) {
      debugPrint('voice start failed: $e');
      _fail('$e');
    }
  }

  void _message(Object? data) {
    final String text;
    if (data is String) {
      text = data;
    } else if (data is List<int>) {
      text = utf8.decode(data);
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
          _play(pcm);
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

  /// Her voice appended to one open buffer stream, so the chunks play back to back.
  Future<void> _play(Int16List pcm) async {
    if (pcm.isEmpty) return;
    var out = _out;
    if (out == null) {
      out = await _speaker.openStream();
      if (_disposed) {
        await out.close();
        return;
      }
      _out = out;
    }
    out.write(pcm.buffer.asUint8List(pcm.offsetInBytes, pcm.lengthInBytes));
    emit(LiveSpeak(_speaker.level));
  }

  /// The user spoke over her: what was queued is dropped.
  Future<void> _stopSpeech() async {
    final out = _out;
    _out = null;
    await out?.close();
    emit(const LiveSpeak(0));
  }

  Future<void> _tool(LiveToolCall c) async {
    _calls++;
    emit(const LiveWorking(true));
    var result = 'ERROR: the tool failed';
    try {
      final r = await _api.send(
        'POST',
        '/voice/tool',
        body: {'name': c.name, 'args': c.args, 'tz': _tz},
      );
      final d = r.data;
      if (r.ok && d is Map && d['result'] is String) result = d['result'] as String;
    } catch (_) {}
    if (_disposed) return;
    _ws?.sink.add(toolResponseMsg(c.id, c.name, result));
    if (--_calls == 0) emit(const LiveWorking(false));
  }

  /// The session ended without the user asking.
  void _fail(String reason) {
    if (_disposed) return;
    dispose();
    ended(reason);
  }

  void dispose() {
    _disposed = true;
    unawaited(_micSub?.cancel());
    _micSub = null;
    unawaited(_mic.close());
    unawaited(_out?.close());
    _out = null;
    unawaited(_speaker.close());
    final ws = _ws;
    _ws = null;
    try {
      ws?.sink.close();
    } catch (_) {}
  }
}
