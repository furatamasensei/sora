// Gemini Live's websocket messages as events and back (the Dart mirror of core/src/live.rs; protocol:
// specs/034-gemini-live-voice/research.md). Pure Dart: the browser session (live_web.dart) feeds it, tests run it.
import 'dart:convert';
import 'dart:typed_data';

sealed class LiveEvent {
  const LiveEvent();
}

class LiveReady extends LiveEvent {
  const LiveReady();
}

/// Her voice: 24 kHz mono PCM16.
class LiveAudio extends LiveEvent {
  const LiveAudio(this.pcm);
  final Int16List pcm;
}

/// A fragment of what the user said.
class LiveHeard extends LiveEvent {
  const LiveHeard(this.text);
  final String text;
}

/// A fragment of what Sora says.
class LiveSaid extends LiveEvent {
  const LiveSaid(this.text);
  final String text;
}

/// The user spoke over her: playback must stop.
class LiveInterrupted extends LiveEvent {
  const LiveInterrupted();
}

class LiveTurnDone extends LiveEvent {
  const LiveTurnDone();
}

class LiveToolCall extends LiveEvent {
  const LiveToolCall({required this.id, required this.name, required this.args});
  final String id, name;
  final Map<String, dynamic> args;
}

/// The session is over: [reason] is Google's goAway, a socket error or 'unavailable' (no ticket); '' = the user ended it.
class LiveClosed extends LiveEvent {
  const LiveClosed(this.reason);
  final String reason;
}

/// Local signals of the browser session, not Google's.
class LiveMic extends LiveEvent {
  const LiveMic(this.level);
  final double level;
}

class LiveSpeak extends LiveEvent {
  const LiveSpeak(this.level);
  final double level;
}

/// A tool call is being answered by the server.
class LiveWorking extends LiveEvent {
  const LiveWorking(this.on);
  final bool on;
}

/// One server message as the events it holds (a message may carry audio, a transcript and the turn's end together);
/// an unreadable one holds none.
List<LiveEvent> parseLiveMessage(String raw) {
  final Object? m;
  try {
    m = jsonDecode(raw);
  } catch (_) {
    return const [];
  }
  if (m is! Map) return const [];
  final out = <LiveEvent>[];
  if (m.containsKey('setupComplete')) out.add(const LiveReady());
  final content = m['serverContent'];
  if (content is Map) {
    final parts = (content['modelTurn'] as Map?)?['parts'];
    if (parts is List) {
      for (final p in parts) {
        final inline = p is Map ? p['inlineData'] : null;
        final data = inline is Map ? inline['data'] : null;
        if (data is String && data.isNotEmpty) {
          final bytes = base64Decode(data);
          // an odd trailing byte is half a sample
          out.add(LiveAudio(bytes.buffer.asInt16List(bytes.offsetInBytes, bytes.length ~/ 2)));
        }
      }
    }
    final heard = (content['inputTranscription'] as Map?)?['text'];
    if (heard is String && heard.isNotEmpty) out.add(LiveHeard(heard));
    final said = (content['outputTranscription'] as Map?)?['text'];
    if (said is String && said.isNotEmpty) out.add(LiveSaid(said));
    if (content['interrupted'] == true) out.add(const LiveInterrupted());
    if (content['turnComplete'] == true) out.add(const LiveTurnDone());
  }
  final calls = (m['toolCall'] as Map?)?['functionCalls'];
  if (calls is List) {
    for (final c in calls) {
      if (c is! Map) continue;
      final args = c['args'];
      out.add(LiveToolCall(id: '${c['id'] ?? ''}', name: '${c['name'] ?? ''}', args: args is Map ? args.cast<String, dynamic>() : {}));
    }
  }
  if (m.containsKey('goAway')) out.add(const LiveClosed('goAway'));
  return out;
}

/// The first message: the model; voice, prompt and tools are locked into the ticket.
String setupMsg(String model) => jsonEncode({'setup': {'model': model}});

/// 16 kHz mono PCM16 from the microphone.
String audioMsg(Int16List pcm) => jsonEncode({
  'realtimeInput': {
    'audio': {'data': base64Encode(pcm.buffer.asUint8List(pcm.offsetInBytes, pcm.lengthInBytes)), 'mimeType': 'audio/pcm;rate=16000'},
  },
});

String toolResponseMsg(String id, String name, String result) => jsonEncode({
  'toolResponse': {
    'functionResponses': [
      {'id': id, 'name': name, 'response': {'result': result}},
    ],
  },
});
