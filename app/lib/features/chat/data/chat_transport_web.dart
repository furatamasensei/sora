import 'dart:async';
import 'dart:convert';

import 'package:sora/core/network/api_client.dart';

import 'chat_bridge.dart';
import 'chat_event.dart';
import 'chat_sse.dart';
import 'chat_transport.dart';

/// Sora in a browser tab: her brain runs on the server (POST /chat), which answers in the same events the hub sends,
/// so the page is the same page.
ChatTransport createChatTransport() => WebChat(api: _api);

/// The browser's one client, shared with `Services` (see `services_web.dart`).
ApiClient? _api;

/// Called once at startup by the web services, before anything chats.
void useChatApi(ApiClient api) => _api = api;

class WebChat implements ChatTransport {
  WebChat({required ApiClient? api}) : _api = api;
  final ApiClient? _api;

  final _events = StreamController<ChatEvent>.broadcast();

  /// What this tab has said and heard, so the server turn knows the conversation: a browser tab keeps it, the server
  /// stores nothing for the web (yet).
  final _history = <Map<String, String>>[];
  static const _keepTurns = 20;

  int _id = 0;
  int _reply = 0;
  bool _writing = false;

  /// Longest a turn may take before the page stops waiting (the server caps it at two minutes anyway).
  static const _limit = Duration(minutes: 2);

  @override
  Stream<ChatEvent> get events => _events.stream;

  @override
  void send(String text, {Attachment? attachment}) {
    // A file cannot be uploaded from a browser tab yet: the words still go (the composer hides the paperclip there).
    if (_writing) return;
    _writing = true;
    final words = text.trim();
    final id = ++_id;
    _emit(ChatEvent(kind: 'user', session: 'web', id: id, text: words, turns: ''));
    _reply = ++_id;
    _emit(ChatEvent(kind: 'start', session: 'web', id: _reply, text: '', turns: ''));
    unawaited(_turn(words));
  }

  Future<void> _turn(String text) async {
    final out = <ChatEvent>[];
    try {
      final api = _api;
      if (api == null) {
        out.add(_failed('error.chatFailed'));
      } else {
        final r = await api
            .send('POST', '/chat', body: {'text': text, 'history': _history, 'tz': DateTime.now().timeZoneOffset.inMinutes}, plain: true)
            .timeout(_limit);
        if (!r.ok) {
          out.add(_failed(_refusal(r)));
        } else {
          final body = r.data is String ? r.data as String : jsonEncode(r.data);
          var answered = '';
          for (final e in sseEvents(body)) {
            // the page opened the reply itself; the server's start would open a second bubble
            if (e.kind == 'start' || e.kind == 'user') continue;
            if (e.kind == 'done' || e.kind == 'part') answered = e.text;
            out.add(ChatEvent(kind: e.kind, session: 'web', id: _reply, text: e.text, turns: e.kind == 'done' ? e.text : ''));
          }
          if (answered.isNotEmpty) {
            _history
              ..add({'role': 'user', 'content': text})
              ..add({'role': 'assistant', 'content': answered});
            if (_history.length > _keepTurns) _history.removeRange(0, _history.length - _keepTurns);
          }
        }
      }
    } on TimeoutException {
      out.add(_failed('error.chatFailed'));
    } finally {
      // ready for the next message before the page hears how this one ended
      _writing = false;
      out.forEach(_emit);
    }
  }

  ChatEvent _failed(String code) => ChatEvent(kind: 'failed', session: 'web', id: _reply, text: code, turns: '');

  /// The server's refusal in the app's words (`nativeText` renders these codes). The reply is asked as text, so a
  /// refusal's JSON body arrives as a string.
  String _refusal(ApiResponse r) {
    var body = r.data;
    if (body is String) {
      try {
        body = jsonDecode(body);
      } catch (_) {}
    }
    return switch (body is Map ? body['code'] : null) {
      'subscription_inactive' => 'error.subscription',
      'quota_exceeded' => 'error.quota',
      _ => 'error.chatFailed',
    };
  }

  void _emit(ChatEvent e) {
    if (!_events.isClosed) _events.add(e);
  }

  /// A buffered request cannot be called back from a page: she finishes the answer she started.
  @override
  void stop() {}

  /// No voice in a browser tab (the composer offers text only).
  @override
  void voice(bool on) {}
  @override
  void speak(String text) {}

  @override
  void newSession() {
    _history.clear();
    _emit(ChatEvent(kind: 'session', session: '', id: 0, text: '', turns: ''));
  }

  /// Stored conversations stay on the phone: a tab opens on a new talk.
  @override
  void open(String id) {}
}