import 'dart:io';
import 'dart:typed_data';

import 'package:sora/src/bindings/bindings.dart';

/// A photo or file sent with a chat message.
class Attachment {
  const Attachment({required this.name, required this.mime, required this.bytes});
  final String name, mime;
  final Uint8List bytes;
  bool get isImage => mime.startsWith('image/');
}

/// The chat's commands to the running Sora (contract: specs/003-chat-composer/contracts/chat-signals.md): the phone's
/// hub on Android, the computer's elsewhere.
abstract class ChatBridge {
  factory ChatBridge() => Platform.isAndroid ? _PhoneBridge() : _DesktopBridge();
  void send(String text, {Attachment? attachment});
  void stop();
  void voice(bool on);
  void speak(String text);
  void newSession();
  void open(String id);
}

/// A message with an attachment goes as one signal (words and file in order); the same on phone and desktop.
void _sendWith(String text, Attachment a) => ChatSend(text: text, name: a.name, mime: a.mime).sendSignalToRust(a.bytes);

class _PhoneBridge implements ChatBridge {
  @override
  void send(String text, {Attachment? attachment}) =>
      attachment == null ? PhoneCommandType(text: text).sendSignalToRust() : _sendWith(text, attachment);
  @override
  void stop() => PhoneCommandStop().sendSignalToRust();
  @override
  void voice(bool on) => PhoneCommandVoice(on: on).sendSignalToRust();
  @override
  void speak(String text) => PhoneCommandSpeak(text: text).sendSignalToRust();
  @override
  void newSession() => PhoneCommandNewSession().sendSignalToRust();
  @override
  void open(String id) => PhoneCommandOpenSession(id: id).sendSignalToRust();
}

class _DesktopBridge implements ChatBridge {
  @override
  void send(String text, {Attachment? attachment}) =>
      attachment == null ? UiCommandSendText(text: text).sendSignalToRust() : _sendWith(text, attachment);
  @override
  void stop() => UiCommandStop().sendSignalToRust();
  @override
  void voice(bool on) => UiCommandVoice(on: on).sendSignalToRust();
  @override
  void speak(String text) => UiCommandSpeak(text: text).sendSignalToRust();
  @override
  void newSession() => UiCommandResetChat().sendSignalToRust();
  @override
  void open(String id) => UiCommandOpenSession(id: id).sendSignalToRust();
}
