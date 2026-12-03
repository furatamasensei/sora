import 'package:sora/core/platform.dart';
import 'package:sora/src/bindings/bindings.dart' as rust;

import 'chat_bridge.dart';
import 'chat_event.dart';
import 'chat_transport.dart';

/// Sora on the phone and the computer: Rust is the brain and the source of truth, so the words go to it as signals
/// and its `ChatEvent`s come back as the shared event.
ChatTransport createChatTransport() => _RustChat();

class _RustChat implements ChatTransport {
  @override
  Stream<ChatEvent> get events => rust.ChatEvent.rustSignalStream.map(
    (p) => ChatEvent(kind: p.message.kind, session: p.message.session, id: p.message.id, text: p.message.text, turns: p.message.turns),
  );

  @override
  void send(String text, {Attachment? attachment}) {
    if (attachment == null) return _sendText(text);
    // a message with a file goes as one signal (words and file in order)
    rust.ChatSend(text: text, name: attachment.name, mime: attachment.mime).sendSignalToRust(attachment.bytes);
  }

  void _sendText(String text) => isAndroid
      ? rust.PhoneCommandType(text: text).sendSignalToRust()
      : rust.UiCommandSendText(text: text).sendSignalToRust();

  @override
  void stop() => isAndroid ? rust.PhoneCommandStop().sendSignalToRust() : rust.UiCommandStop().sendSignalToRust();

  @override
  void voice(bool on) => isAndroid ? rust.PhoneCommandVoice(on: on).sendSignalToRust() : rust.UiCommandVoice(on: on).sendSignalToRust();

  @override
  void speak(String text) => isAndroid ? rust.PhoneCommandSpeak(text: text).sendSignalToRust() : rust.UiCommandSpeak(text: text).sendSignalToRust();

  @override
  void newSession() => isAndroid ? rust.PhoneCommandNewSession().sendSignalToRust() : rust.UiCommandResetChat().sendSignalToRust();

  @override
  void open(String id) => isAndroid ? rust.PhoneCommandOpenSession(id: id).sendSignalToRust() : rust.UiCommandOpenSession(id: id).sendSignalToRust();
}
