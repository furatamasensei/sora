import 'dart:convert';

import 'chat_event.dart';

/// The events in a server-sent-events body: every `data:` line that carries a JSON frame. Comments and blank lines
/// are skipped, so anything the browser or the server added around the frames changes nothing.
List<ChatEvent> sseEvents(String body) {
  final events = <ChatEvent>[];
  for (final line in body.split('\n')) {
    if (!line.startsWith('data: ')) continue;
    final frame = sseFrame(line.substring(6).trim());
    if (frame != null) events.add(frame);
  }
  return events;
}

/// One `data:` line's JSON frame, or null when it is not one.
ChatEvent? sseFrame(String data) {
  if (data.isEmpty) return null;
  try {
    final decoded = jsonDecode(data);
    return decoded is Map<String, dynamic> ? ChatEvent.fromFrame(decoded) : null;
  } catch (_) {
    return null;
  }
}