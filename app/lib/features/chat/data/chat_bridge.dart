import 'dart:typed_data';

/// A photo or file sent with a chat message.
class Attachment {
  const Attachment({required this.name, required this.mime, required this.bytes});
  final String name, mime;
  final Uint8List bytes;
  bool get isImage => mime.startsWith('image/');
}

/// The chat's commands (contract: specs/003-chat-composer/contracts/chat-signals.md): the server runs the brain on
/// every platform (POST /chat).
abstract class ChatBridge {
  void send(String text, {Attachment? attachment});
  void stop();
  void voice(bool on);
  void speak(String text);
  void newSession();
  void open(String id);

  /// A photo stored with a past turn (its `/attachments` id); null when it cannot be read.
  Future<Uint8List?> image(String id);

  /// The title of a pasted Google Sheets/Docs/Slides link, read with the owner's grant; null when unknown.
  Future<String?> linkTitle(String url);
}