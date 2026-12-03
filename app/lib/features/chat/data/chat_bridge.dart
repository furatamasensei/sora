import 'dart:typed_data';

/// A photo or file sent with a chat message.
class Attachment {
  const Attachment({required this.name, required this.mime, required this.bytes});
  final String name, mime;
  final Uint8List bytes;
  bool get isImage => mime.startsWith('image/');
}

/// The chat's commands wherever Sora runs (contract: specs/003-chat-composer/contracts/chat-signals.md): the hub on
/// this device, or the server behind a browser tab.
abstract class ChatBridge {
  void send(String text, {Attachment? attachment});
  void stop();
  void voice(bool on);
  void speak(String text);
  void newSession();
  void open(String id);
}