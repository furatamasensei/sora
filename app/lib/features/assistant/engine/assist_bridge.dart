// The phone's assistant card (Android's assistant gesture, `SoraSession.kt`) and Sora's brain: the card opens the
// voice loop at once, and the card shows what Sora hears and says. One brain: this is the same running Sora as the
// app's (contracts: specs/002-default-assistant/contracts/assist-channel.md).
import 'dart:async';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/services.dart';

import 'engine.dart';
import 'engine_texts.dart';
import 'voice_loop.dart';

/// What the view held when a card opened: only words after that are the card's (seen: a reopened card showed the
/// last session's question and answer).
class AssistBase {
  const AssistBase(this.heardId, this.reply);
  factory AssistBase.of(SoraView? v) => AssistBase(v?.heardId ?? -1, v?.reply ?? '');
  final int heardId;
  final String reply;
}

/// What the card shows for Sora's current view.
Map<String, String> cardView(SoraView? v, {required bool speaking, AssistBase base = const AssistBase(-1, '')}) {
  if (v == null) {
    return {'state': 'listening', 'heard': '', 'reply': '', 'note': engineTexts.engineCardPreparing};
  }
  final state = v.listen == 'busy' ? (speaking ? 'speaking' : 'thinking') : 'listening';
  return {
    'state': state,
    'heard': v.heardId != base.heardId ? v.heard : '',
    'reply': v.reply != base.reply ? v.reply : '',
    'note': v.signedOut ? engineTexts.engineCardSignedOut : '',
  };
}

/// Whether the assistant card is currently silent (neither Sora nor the user is active).
bool cardSilent(SoraView? v, {required bool speaking}) =>
    !speaking && (v == null || (v.listen != 'busy' && !v.userVoice));

class AssistBridge {
  AssistBridge(this._engine, this._loop) {
    _channel.setMethodCallHandler(_onCall);
    _engine.addListener(_relay);
  }

  static const _channel = MethodChannel('sora/assist');
  final Engine _engine;
  final VoiceLoop _loop;
  bool _open = false;
  bool _wasBusy = false;
  bool _typed = false;
  Map<String, String>? _last;
  AssistBase _base = const AssistBase(-1, '');
  Timer? _silence;

  void _close() {
    _silence?.cancel();
    _silence = null;
    _open = false;
    _loop.assist(false);
    _channel.invokeMethod('close');
  }

  /// Whether Sora is the phone's default assistant (the settings row).
  static Future<bool> isAssistant() async => await _channel.invokeMethod<bool>('isAssistant') ?? false;

  /// The system page where the user picks the default assistant.
  static Future<void> openSettings() => _channel.invokeMethod('openAssistantSettings');

  /// Opens the assistant card over the current app (when Sora is the default assistant).
  static Future<bool> showCard() async => await _channel.invokeMethod<bool>('showCard') ?? false;

  Future<Object?> _onCall(MethodCall c) async {
    switch (c.method) {
      case 'start':
        _silence?.cancel();
        _silence = null;
        _open = true;
        _wasBusy = false;
        _typed = false;
        _last = null;
        _base = AssistBase.of(_engine.view);
        final fromWake = c.arguments is Map && (c.arguments as Map)['wake'] == true;
        _loop.assist(true, trusted: !fromWake);
        _relay();
        return _engine.view != null && !_engine.view!.signedOut;
      case 'assistantChanged':
        _loop.setBackgroundWake(c.arguments == true);
        return null;
      case 'type':
        // the owner types (in public): the card stays until they close it, the reply is not spoken
        _silence?.cancel();
        _silence = null;
        _typed = true;
        _loop.type('${c.arguments}');
        return null;
      case 'stop':
        _silence?.cancel();
        _silence = null;
        _open = false;
        _loop.assist(false);
        return null;
      case 'openCamera':
        _silence?.cancel();
        _silence = null;
        _open = false;
        _loop.assist(false);
        _engine.openCamera?.call();
        return null;
    }
    return null;
  }

  void _relay() {
    if (!_open) return;
    final v = _engine.view;
    // the conversation ended ("makasih", "udah"): the card goes away by itself
    if (_wasBusy && !_typed && v != null && v.listen == 'idle') {
      _close();
      return;
    }
    _wasBusy |= v?.listen == 'busy';
    if (_typed || !cardSilent(v, speaking: _engine.speaking)) {
      _silence?.cancel();
      _silence = null;
    } else {
      _silence ??= Timer(cardSilence, () {
        if (_open) _close();
      });
    }
    // the card's orb and edge glow follow the voice
    _channel.invokeMethod('level', {'mic': _engine.liveMicLevel(), 'voice': _engine.voiceLevel()});
    final card = cardView(v, speaking: _engine.speaking, base: _base);
    if (mapEquals(card, _last)) return;
    _last = card;
    _channel.invokeMethod('view', card);
  }
}
