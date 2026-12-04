import 'chat_bridge.dart';
import 'chat_event.dart';
import 'chat_transport_platform.dart' show createChatTransport;

export 'chat_transport_platform.dart' show createChatTransport;

/// Everything the chat page needs from wherever Sora runs: the words it sends, and the events that come back.
abstract class ChatTransport implements ChatBridge {
  Stream<ChatEvent> get events;
}

/// The one transport of this app run: the hub's signals on the phone and the computer, the server's turn in a
/// browser (created on first use).
final ChatTransport chatTransport = createChatTransport();