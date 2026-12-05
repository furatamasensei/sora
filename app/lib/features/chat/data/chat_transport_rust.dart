import 'dart:async';

import 'package:sora/core/network/api_client.dart';
import 'package:sora/core/platform.dart';
import 'package:sora/features/assistant/data/live_token.dart';
import 'package:sora/src/bindings/bindings.dart' as rust;

import 'chat_bridge.dart';
import 'chat_event.dart';
import 'chat_transport.dart';

/// Sora on the phone and the computer: Rust is the brain and the source of truth, so the words go to it as signals
/// and its `ChatEvent`s come back as the shared event.
ChatTransport createChatTransport() => _RustChat();

/// The app's one client, for the Gemini Live ticket voice mode asks the server for (specs/034).
ApiClient? _api;

/// Called once at startup by the phone/computer services, before anything chats.
void useChatApi(ApiClient api) => _api = api;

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
  void voice(bool on) {
    if (!on) return _voice(false, null);
    // voice mode runs through Gemini Live when the server hands out a ticket; without one Rust keeps its own pipeline
    final api = _api;
    if (api == null) return _voice(true, null);
    unawaited(
      fetchLiveTicket(api, DateTime.now().timeZoneOffset.inMinutes).then((r) => _voice(true, r.$1), onError: (Object _) => _voice(true, null)),
    );
  }

  void _voice(bool on, LiveTicket? live) {
    final (token, model) = (live?.token ?? '', live?.model ?? '');
    isAndroid
        ? rust.PhoneCommandVoice(on: on, liveToken: token, liveModel: model).sendSignalToRust()
        : rust.UiCommandVoice(on: on, liveToken: token, liveModel: model).sendSignalToRust();
  }

  @override
  void speak(String text) => isAndroid ? rust.PhoneCommandSpeak(text: text).sendSignalToRust() : rust.UiCommandSpeak(text: text).sendSignalToRust();

  @override
  void newSession() => isAndroid ? rust.PhoneCommandNewSession().sendSignalToRust() : rust.UiCommandResetChat().sendSignalToRust();

  @override
  void open(String id) => isAndroid ? rust.PhoneCommandOpenSession(id: id).sendSignalToRust() : rust.UiCommandOpenSession(id: id).sendSignalToRust();
}
