import 'dart:io';

import 'package:sora/src/bindings/bindings.dart';

/// The chat's commands to the running Sora (contract: specs/003-chat-composer/contracts/chat-signals.md): the phone's
/// hub on Android, the computer's elsewhere.
abstract class ChatBridge {
  factory ChatBridge() => Platform.isAndroid ? _PhoneBridge() : _DesktopBridge();
  void send(String text);
  void stop();
  void voice(bool on);
  void speak(String text);
  void newSession();
  void open(String id);
}

class _PhoneBridge implements ChatBridge {
  @override
  void send(String text) => PhoneCommandType(text: text).sendSignalToRust();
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
  void send(String text) => UiCommandSendText(text: text).sendSignalToRust();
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
