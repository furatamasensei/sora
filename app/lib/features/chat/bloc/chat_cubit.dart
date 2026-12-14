// The app's conversation with Sora as the chat page shows it. The server's turn is the source of truth: this only
// mirrors its `ChatEvent`s (contract: specs/003-chat-composer/contracts/chat-signals.md), adding the user's typed
// message at once so sending feels instant.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../core/analytics.dart';

import '../data/chat_bridge.dart';
import '../data/chat_event.dart';
import '../data/chat_transport.dart';

enum ReplyStatus { writing, done, stopped, failed }

/// Sends a rating with its exchange (the `SessionsRepository`'s `rate`); false = not delivered.
typedef Rate = Future<bool> Function({
  required String message,
  required String rating,
  required String question,
  required String answer,
});

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.fromUser,
    required this.text,
    this.status = ReplyStatus.done,
    this.activity = '',
    this.saved = '',
    this.rating = '',
    this.attachment,
    this.imageId,
    this.memories = const [],
  });

  /// The turn's message number in this conversation; -1 = typed here and not echoed yet.
  final int id;
  final bool fromUser;
  final String text;
  final ReplyStatus status;

  /// What Sora is doing while no text has come yet ("Mencari di web…").
  final String activity;

  /// Sora's reply as stored (secrets from notes as `[rahasia]`): the only text a rating sends.
  final String saved;

  /// '', 'up' or 'down'.
  final String rating;

  /// The photo or file the user sent with this message (shown in the bubble; not kept in stored conversations).
  final Attachment? attachment;

  /// A photo the user sent in a reopened conversation: its stored id, the bytes fetched with [ChatCubit.image].
  final String? imageId;

  /// Facts Sora kept about the owner during this reply (the server's `memory` events), shown beside it.
  final List<String> memories;

  ChatMessage copyWith({
    int? id,
    String? text,
    ReplyStatus? status,
    String? activity,
    String? saved,
    String? rating,
    List<String>? memories,
  }) =>
      ChatMessage(
        id: id ?? this.id,
        fromUser: fromUser,
        text: text ?? this.text,
        status: status ?? this.status,
        activity: activity ?? this.activity,
        saved: saved ?? this.saved,
        rating: rating ?? this.rating,
        attachment: attachment,
        imageId: imageId,
        memories: memories ?? this.memories,
      );
}

class ChatState {
  const ChatState({this.messages = const [], this.session = '', this.voice = false, this.title = ''});
  final List<ChatMessage> messages;
  final String session;

  /// The conversation's title, written by Sora after her first answer ('' until then).
  final String title;

  /// Voice mode (big orb, listening, replies spoken); text mode otherwise.
  final bool voice;

  bool get writing => messages.isNotEmpty && messages.last.status == ReplyStatus.writing;

  ChatState copyWith({List<ChatMessage>? messages, String? session, bool? voice, String? title}) => ChatState(
    messages: messages ?? this.messages,
    session: session ?? this.session,
    voice: voice ?? this.voice,
    title: title ?? this.title,
  );
}

class ChatCubit extends Cubit<ChatState> {
  factory ChatCubit({ChatBridge? bridge, Stream<ChatEvent>? events, Rate? rate, Analytics analytics = const NoAnalytics()}) {
    // one transport carries both the words out and the events back: the server's turn on every platform (see
    // chat_transport.dart)
    final transport = chatTransport;
    return ChatCubit._(bridge: bridge ?? transport, events: events ?? transport.events, rate: rate, analytics: analytics);
  }

  ChatCubit._({required ChatBridge bridge, required Stream<ChatEvent> events, required Rate? rate, required Analytics analytics})
    : _bridge = bridge,
      _rate = rate,
      _analytics = analytics,
      super(const ChatState()) {
    _sub = events.listen(_on);
  }

  final ChatBridge _bridge;
  final Rate? _rate;
  final Analytics _analytics;
  late final StreamSubscription<ChatEvent> _sub;

  /// Sends the words, and a photo or file with them (words may then be empty).
  void send(String text, {Attachment? attachment}) {
    var t = text.trim();
    if ((t.isEmpty && attachment == null) || state.writing) return;
    emit(
      state.copyWith(
        messages: [
          ...state.messages,
          ChatMessage(id: -1, fromUser: true, text: t, attachment: attachment),
        ],
      ),
    );
    if (attachment != null) _analytics.event('attachment', {'type': attachment.isImage ? 'image' : _kind(attachment.mime)});
    _log('kamu', t);
    _bridge.send(t, attachment: attachment);
  }

  /// Debug builds only: the conversation on the floating log panel, one line per turn (never in a release build).
  static void _log(String who, String text) {
    if (!kDebugMode) return;
    final flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    debugPrint('chat ▸ $who: ${flat.length > 400 ? '${flat.substring(0, 400)}…' : flat}');
  }
  /// A file's kind for analytics, never its name.
  static String _kind(String mime) => mime == 'application/pdf' ? 'pdf' : mime.startsWith('audio/') ? 'audio' : 'file';

  void stop() => _bridge.stop();
  /// Voice mode shows at once, not when the `mode` event comes back (seconds while the mic starts): until then
  /// Back would leave the app instead of ending voice mode. The hub's `mode` event still has the last word.
  void setVoice(bool on) {
    // the view ends voice mode when it goes away, which can be after the cubit closed
    if (!isClosed) emit(state.copyWith(voice: on));
    _bridge.voice(on);
  }
  void speak(String text) => _bridge.speak(text);
  void newChat() => _bridge.newSession();
  void open(String id) => _bridge.open(id);
  Future<Uint8List?> image(String id) => _bridge.image(id);

  Future<String?> linkTitle(String url) => _bridge.linkTitle(url);

  /// Thumbs up/down on a reply: shown at once, sent to the team with the exchange in its stored form. False = not
  /// sent (the choice stays shown, the page tells the user).
  Future<bool> rate(ChatMessage reply, String rating) async {
    final i = state.messages.indexOf(reply);
    if (i < 0 || reply.fromUser) return false;
    final m = [...state.messages]..[i] = reply.copyWith(rating: rating);
    emit(state.copyWith(messages: m));
    _analytics.event('reply_rated', {'rating': rating});
    final question = state.messages
        .take(i)
        .lastWhere((x) => x.fromUser, orElse: () => const ChatMessage(id: -1, fromUser: true, text: ''))
        .text;
    final send = _rate;
    if (send == null) return false;
    return send(
      message: '${state.session}_${reply.id}',
      rating: rating,
      question: question,
      // a reply without a stored form (stopped) holds no note secret: only finished turns are stored
      answer: reply.saved.isNotEmpty ? reply.saved : reply.text,
    );
  }

  void _on(ChatEvent e) {
    switch (e.kind) {
      case 'session':
        final turns = e.turns.isEmpty ? const [] : jsonDecode(e.turns) as List;
        var i = 0;
        emit(
          state.copyWith(
            session: e.session,
            title: '', // a stored one follows as its own event
            messages: [
              for (final t in turns.cast<Map>())
                ChatMessage(
                  id: i++,
                  fromUser: t['role'] == 'user',
                  text: '${t['text'] ?? ''}',
                  saved: '${t['text'] ?? ''}',
                  imageId: t['image'] is String ? t['image'] as String : null,
                ),
            ],
          ),
        );
        if (kDebugMode) {
          debugPrint('chat ▸ sesi ${e.session}: ${turns.length} pesan tersimpan');
          for (final t in turns.cast<Map>().toList().reversed.take(6).toList().reversed) {
            _log(t['role'] == 'user' ? 'kamu' : 'sora', '${t['text'] ?? ''}');
          }
        }      case 'mode':
        emit(state.copyWith(voice: e.text == 'voice'));
      case 'title':
        emit(state.copyWith(title: e.text));
      case 'tool':
        // the tool's name only (no arguments)
        _analytics.event('tool_used', {'tool': e.text});
        if (kDebugMode) debugPrint('chat ▸ tool: ${e.text}');
      case 'user':
        _analytics.event('turn', {'mode': state.voice ? 'voice' : 'text'});
        final m = [...state.messages];
        // the message typed here, now echoed by the turn
        final i = m.lastIndexWhere((x) => x.id == -1 && x.text == e.text);
        if (i >= 0) {
          m[i] = m[i].copyWith(id: e.id);
        } else {
          m.add(ChatMessage(id: e.id, fromUser: true, text: e.text));
        }
        emit(state.copyWith(session: e.session, messages: m));
        // a typed message was logged when it was sent; only a voice (or another device's) turn logs here
        if (i < 0) _log('kamu', e.text);
      case 'start':
        emit(
          state.copyWith(
            messages: [
              ...state.messages,
              ChatMessage(id: e.id, fromUser: false, text: '', status: ReplyStatus.writing),
            ],
          ),
        );
      case 'part':
        _reply(e.id, (m) => m.copyWith(text: e.text));
      case 'activity':
        _reply(e.id, (m) => m.copyWith(activity: e.text));
      case 'memory':
        _reply(e.id, (m) => m.copyWith(memories: [...m.memories, e.text]));
      case 'done':
        _analytics.event('reply_done');
        _log('sora', e.text);
        _reply(
          e.id,
          (m) => m.copyWith(text: e.text.isEmpty ? m.text : e.text, status: ReplyStatus.done, saved: e.turns),
        );
      case 'stopped':
        _reply(e.id, (m) => m.copyWith(text: e.text.isEmpty ? m.text : e.text, status: ReplyStatus.stopped));
      case 'failed':
        // the refusal lines of contracts/refusals.md (008), else a plain failure
        final reason = e.text.startsWith('error.quota') || e.text.startsWith('Kuota') // l10n-ignore: server refusal prefix matched for analytics, not shown
            ? 'quota'
            : e.text.startsWith('error.subscription') || e.text.startsWith('Langganan') // l10n-ignore: server refusal prefix matched for analytics, not shown
            ? 'subscription'
            : 'other';
        _analytics.event('reply_failed', {'reason': reason});
        _log('gagal', e.text);
        _reply(e.id, (m) => m.copyWith(text: e.text, status: ReplyStatus.failed));
    }
  }

  void _reply(int id, ChatMessage Function(ChatMessage) f) {
    final i = state.messages.lastIndexWhere((m) => !m.fromUser && m.id == id);
    if (i < 0) return;
    final m = [...state.messages]..[i] = f(state.messages[i]);
    emit(state.copyWith(messages: m));
  }

  @override
  Future<void> close() {
    _sub.cancel();
    return super.close();
  }
}
