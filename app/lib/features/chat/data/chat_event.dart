/// One chat event, in the shape the hub already sends (specs/003-chat-composer/contracts/chat-signals.md). The page
/// does not care whether Sora's brain runs in Rust on this device or on the server behind a browser tab.
class ChatEvent {
  const ChatEvent({
    required this.kind,
    required this.session,
    required this.id,
    required this.text,
    required this.turns,
    this.call,
  });

  /// A server frame (`data: {"kind": "part", "text": "..."}`) as the same event.
  factory ChatEvent.fromFrame(Map<String, dynamic> frame) => ChatEvent(
    kind: '${frame['kind'] ?? ''}',
    session: '${frame['session'] ?? ''}',
    id: (frame['id'] as num?)?.toInt() ?? 0,
    text: '${frame['text'] ?? ''}',
    turns: '${frame['turns'] ?? ''}',
    call: frame['call'] is Map
        ? (frame['call'] as Map).cast<String, dynamic>()
        : null,
  );

  /// session / user / start / part / activity / tool / done / stopped / failed / mode / title / device_call.
  final String kind;
  final String session;
  final int id;
  final String text;

  /// A session's messages as JSON, or a finished reply's stored form.
  final String turns;

  /// The tool a `device_call` asks this device to run (`{id, name, args}`); null on every other event.
  final Map<String, dynamic>? call;
}
