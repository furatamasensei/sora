import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:dio/dio.dart' show CancelToken, DioException;
import 'package:sora/core/network/api_client.dart';
import 'package:sora/core/platform.dart';
import 'package:sora/features/assistant/engine/device_tools.dart';
import 'package:sora/features/assistant/engine/live_client.dart';
import 'package:sora/features/assistant/engine/live_events.dart';

import 'chat_bridge.dart';
import 'chat_event.dart';
import 'chat_sse.dart';
import 'chat_transport.dart';

/// Sora on the phone, the computer and in a browser tab: her brain runs on the server (POST /chat), which answers in
/// the same events the hub used to send, so every platform is the same chat.
ChatTransport createChatTransport() => ServerChat(api: _api, devices: _devices);

/// The app's one client, shared with `Services` (see `services_io.dart` and `services_web.dart`).
ApiClient? _api;

/// What this device can run when the server asks (the phone's tools; none in a browser or on a computer yet).
DeviceTools _devices = DeviceTools.none;

/// The phone's own voice pipeline (wake-free listening, STT, this chat, TTS), set by the phone engine; elsewhere
/// voice mode is a live session.
void Function(bool on, void Function() ended)? voiceMode;

/// Where the device is (lat, lon) for nearby searches, set by the phone engine; null when not allowed or unknown.
Future<(double, double)?> Function()? whereAmI;

/// Reads a reply aloud (the bubble's speaker button), set by the phone engine.
void Function(String text)? speakAloud;

/// Called once at startup by the platform services, before anything chats.
void useChatApi(ApiClient api, {DeviceTools devices = DeviceTools.none}) {
  _api = api;
  _devices = devices;
}

class ServerChat implements ChatTransport {
  ServerChat({required ApiClient? api, DeviceTools devices = DeviceTools.none}) : _api = api, _devices = devices {
    liveClient.events.listen(_live);
  }
  final ApiClient? _api;
  final DeviceTools _devices;

  final _events = StreamController<ChatEvent>.broadcast();

  /// What this device has said and heard, so the server turn knows the conversation: the server keeps no turn state.
  final _history = <Map<String, String>>[];

  /// The photo the user sent with a turn: [_history] index → its `/attachments` id, stored with the talk (the
  /// model's history carries words only).
  final _images = <int, String>{};

  /// A long talk's compaction: the summary of its first [_summarized] turns, sent in their place (the full
  /// transcript stays in [_history] for the owner and `/sessions`).
  String _summary = '';
  int _summarized = 0;
  bool _compacting = false;

  /// The newest turns a compaction leaves as they are.
  static const _keepRecent = 6;

  /// The conversation's key in `/sessions` (made here, like the hub made it) and when it started, Unix seconds.
  String _session = _newSessionId();
  int _started = _now();

  /// Whether this talk already reached `/sessions` (the first save is also when the oldest talks are dropped).
  bool _stored = false;

  /// The talk's title: the server names it with its first answer, and it is saved with the talk.
  String _title = '';

  /// Stored talks kept past the newest, counting this one.
  static const _keepTalks = 50;

  /// At most this many device calls answer one user message; the model is not allowed to loop the phone forever.
  static const _maxDeviceCalls = 4;

  int _id = 0;
  int _reply = 0;
  bool _writing = false;

  /// The running turn's request, cancelled by [stop]; the server ends the turn when its stream closes.
  CancelToken? _cancel;

  /// The reply shown so far, kept in the bubble when the owner stops it.
  String _shown = '';

  /// A spoken turn: the reply reaches the voice loop as `spoken_part`/`spoken_done`, and the bubble fills as the
  /// words are said ([reveal]), the full reply landing with [finishSpoken].
  bool _spoken = false;
  ChatEvent? _spokenDone;

  /// 1.5 MB of base64, matching the server's `MAX_IMAGE`.
  static const maxChatImageBase64 = 1572864;

  void sendSpoken(String text, {Attachment? attachment}) {
    _spoken = true;
    _spokenDone = null;
    send(text, attachment: attachment);
  }

  /// The part of the reply said so far, shown in the bubble.
  void reveal(String text) {
    // only a spoken turn's own bubble; a reply read again on request stays as it is
    if (_spoken) _emit(ChatEvent(kind: 'part', session: _session, id: _reply, text: text, turns: ''));
  }

  /// The spoken reply is over: the bubble gets the whole reply.
  void finishSpoken() {
    final done = _spokenDone;
    _spoken = false;
    _spokenDone = null;
    if (done != null) _emit(done);
  }

  /// Longest a turn may take before the page stops waiting (the server caps it at two minutes anyway).
  static const _limit = Duration(minutes: 2);

  @override
  Stream<ChatEvent> get events => _events.stream;

  @override
  void send(String text, {Attachment? attachment}) {
    if (_writing) return;
    _writing = true;
    final words = text.trim();
    String? image;
    if (attachment != null && attachment.isImage) {
      final b64 = base64Encode(attachment.bytes);
      if (b64.length <= maxChatImageBase64) image = b64;
    }
    // stored for the talk's next opening, uploaded while the model reads it
    final upload = attachment != null && attachment.isImage ? _upload(attachment) : null;
    final id = ++_id;
    _emit(ChatEvent(kind: 'user', session: _session, id: id, text: words, turns: ''));
    _reply = ++_id;
    _emit(ChatEvent(kind: 'start', session: _session, id: _reply, text: '', turns: ''));
    unawaited(_turn(words, image: image, upload: upload));
  }

  /// The photo's `/attachments` id; null when it could not be stored (the talk is saved without it).
  Future<String?> _upload(Attachment a) async {
    final api = _api;
    if (api == null) return null;
    final r = await api.upload('/attachments', a.bytes, mime: a.mime, name: a.name);
    final id = r.ok && r.data is Map ? (r.data as Map)['id'] : null;
    return id is String ? id : null;
  }

  final _photos = <String, Future<Uint8List?>>{};
  final _titles = <String, Future<String?>>{};

  @override
  Future<Uint8List?> image(String id) {
    final api = _api;
    if (api == null) return Future.value();
    // fetched once per run (a stored photo never changes under its id); a failed fetch is tried again next time
    return _photos[id] ??= api.download('/attachments/$id').then((r) {
      if (r.$2 == null) _photos.remove(id);
      return r.$2;
    });
  }

  @override
  Future<String?> linkTitle(String url) {
    final api = _api;
    if (api == null) return Future.value();
    // once per run, like the photos; a failed read is tried again next time
    return _titles[url] ??= api.send('POST', '/integrations/links/title', body: {'url': url}).then((r) {
      final data = r.data;
      final title = r.status == 200 && data is Map ? data['title'] as String? : null;
      if (title == null) _titles.remove(url);
      return title;
    }, onError: (_) {
      _titles.remove(url);
      return null;
    });
  }

  Future<void> _turn(String text, {String? image, Future<String?>? upload}) async {
    final out = <ChatEvent>[];
    var answered = '';
    final cancel = _cancel = CancelToken();
    _shown = '';
    try {
      final api = _api;
      if (api == null) {
        out.add(_failed('error.chatFailed'));
      } else {
        // One request per model step: a `device_call` is answered by a new request carrying its result, and the
        // reply keeps filling the bubble this turn already opened.
        var resume = const <String, Object?>{};
        var calls = 0;
        while (true) {
          // streamed: each part fills the bubble as it arrives; the turn's end waits for `finally`
          final at = await whereAmI?.call();
          final (status, lines) = await api.streamLines(
            '/chat',
            body: _body(text, resume, at, image: resume.isEmpty ? image : null),
            cancel: cancel,
          );
          if (cancel.isCancelled) break;
          if (lines == null || status < 200 || status >= 300) {
            out.add(_failed(_refusal(lines == null ? '' : (await lines.toList()).join())));
            break;
          }
          ChatEvent? call;
          await for (final line in lines.timeout(_limit)) {
            if (!line.startsWith('data: ')) continue;
            final e = sseFrame(line.substring(6).trim());
            // the page opened the reply itself; the server's start would open a second bubble
            if (e == null || e.kind == 'start' || e.kind == 'user') continue;
            if (e.kind == 'device_call') {
              call = e;
              continue;
            }
            if (cancel.isCancelled) break;
            if (e.kind == 'done' || e.kind == 'part') answered = _shown = e.text;
            if (e.kind == 'title') _title = e.text;
            final shown = ChatEvent(kind: e.kind, session: _session, id: _reply, text: e.text, turns: e.kind == 'done' ? e.text : '');
            if (_spoken && e.kind == 'done') {
              _spokenDone = shown;
              out.add(ChatEvent(kind: 'spoken_done', session: _session, id: _reply, text: e.text, turns: ''));
            } else if (_spoken && e.kind == 'part') {
              _emit(ChatEvent(kind: 'spoken_part', session: _session, id: _reply, text: e.text, turns: ''));
            } else if (const {'done', 'failed', 'stopped'}.contains(e.kind)) {
              out.add(shown);
            } else {
              _emit(shown);
            }
          }
          final wanted = call?.call;
          if (wanted == null || cancel.isCancelled) break;
          if (++calls > _maxDeviceCalls) {
            out.add(_failed('error.chatFailed'));
            break;
          }
          final result = await _devices.run('${wanted['name']}', (wanted['args'] as Map?)?.cast<String, dynamic>() ?? const {});
          if (cancel.isCancelled) break;
          resume = {
            'call': wanted,
            'result': {'text': result.text, if (result.image != null) 'image': result.image},
          };
        }
        // a stopped reply is not part of the talk the model sees next
        if (answered.isNotEmpty && !cancel.isCancelled) {
          final photo = await upload;
          if (photo != null) _images[_history.length] = photo;
          _history
            ..add({'role': 'user', 'content': text})
            ..add({'role': 'assistant', 'content': answered});
          unawaited(_save());
          if (!_compacting && needsCompact(_summary, _history.skip(_summarized))) unawaited(_compact());
        }
      }
    } on TimeoutException {
      out.add(_failed('error.chatFailed'));
    } on DioException catch (_) {
      // the stream closing because the owner stopped it; any other break is a failed turn
      if (!cancel.isCancelled) out.add(_failed('error.chatFailed'));
    } finally {
      // a stopped turn already ended in [stop], and a newer turn may be running now
      if (!cancel.isCancelled) {
        // ready for the next message before the page hears how this one ended
        _writing = false;
        out.forEach(_emit);
      }
    }
  }

  /// The turn's body: the same words every round, plus this device's tools and, after a device call, its answer.
  Map<String, Object?> _body(String text, Map<String, Object?> resume, (double, double)? at, {String? image}) => {
    'text': text,
    'image': ?image,
    'history': _history.sublist(_summarized),
    if (_summary.isNotEmpty) 'summary': _summary,
    'tz': DateTime.now().timeZoneOffset.inSeconds, // seconds east of UTC, as the server's clock math takes it
    'lang': Intl.getCurrentLocale(), // the server's own fixed lines (plan cards) follow the app's language
    // the server picks Sora's prompt by where she runs
    'surface': isAndroid ? 'phone' : (isDesktop ? 'desktop' : 'web'),
    if (_devices.specs.isNotEmpty) 'device_tools': _devices.specs,
    if (resume.isNotEmpty) 'resume': resume,
    if (at != null) 'location': {'lat': at.$1, 'lon': at.$2},
  };

  /// Saves the finished talk to `/sessions` (the device's own key), so any device can open it again.
  Future<void> _save() async {
    final api = _api;
    if (api == null || _history.isEmpty) return;
    final first = !_stored;
    final ok = (await api.send('PUT', '/sessions', body: {
      if (first) ...await _stale(api),
      _session: {
        'started': _started,
        'updated': _now(),
        'device': platformName,
        if (_title.isNotEmpty) 'title': _title,
        'turns': [
          for (final (i, m) in _history.indexed) {'role': m['role'], 'text': m['content'], 'image': ?_images[i]},
        ],
        if (_summary.isNotEmpty) ...{'summary': _summary, 'summarized': _summarized},
      },
    })).ok;
    if (ok) _stored = true;
  }

  /// Background compaction (`/chat/compact`): the summary so far plus the turns before the newest few become one
  /// summary. The chat goes on meanwhile; a failure leaves the talk as it was and the next turn tries again.
  Future<void> _compact() async {
    final api = _api;
    final upto = _history.length - _keepRecent;
    if (api == null || upto <= _summarized) return;
    _compacting = true;
    final session = _session;
    try {
      final r = await api.send(
        'POST',
        '/chat/compact',
        body: {'summary': _summary, 'history': _history.sublist(_summarized, upto), 'tz': DateTime.now().timeZoneOffset.inSeconds},
        receiveTimeout: const Duration(minutes: 3), // up to 400k tokens read before the first word
      );
      final summary = r.ok && r.data is Map ? '${(r.data as Map)['summary'] ?? ''}'.trim() : '';
      if (summary.isEmpty || session != _session) return; // another talk opened meanwhile
      _summary = summary;
      _summarized = upto;
      unawaited(_save());
    } finally {
      _compacting = false;
    }
  }

  /// The least recently active talks past the fiftieth, dropped with a new talk's first save (as the hub did).
  Future<Map<String, Object?>> _stale(ApiClient api) async {
    final r = await api.get('/sessions');
    if (!r.ok || r.data is! Map) return const {};
    final others = [
      for (final e in (r.data as Map).entries)
        if ('${e.key}' != _session && e.value is Map) e,
    ]..sort((a, b) => _updated(b.value as Map).compareTo(_updated(a.value as Map)));
    return {for (final e in others.skip(_keepTalks - 1)) '${e.key}': null};
  }

  static int _updated(Map talk) => (talk['updated'] as num?)?.toInt() ?? (talk['started'] as num?)?.toInt() ?? 0;

  ChatEvent _failed(String code) => ChatEvent(kind: 'failed', session: _session, id: _reply, text: code, turns: '');

  /// The server's refusal in the app's words (`nativeText` renders these codes). The reply is asked as text, so a
  /// refusal's JSON body arrives as streamed text.
  String _refusal(String raw) {
    Object? body;
    try {
      body = jsonDecode(raw);
    } catch (_) {}
    return switch (body is Map ? body['code'] : null) {
      'subscription_inactive' => 'error.subscription',
      'quota_exceeded' => 'error.quota',
      _ => 'error.chatFailed',
    };
  }

  void _emit(ChatEvent e) {
    if (!_events.isClosed) _events.add(e);
  }

  /// Ends the running turn at once: its request is cancelled (the server stops with it), the bubble keeps what was
  /// shown, and the next message can go.
  @override
  void stop() {
    final cancel = _cancel;
    if (!_writing || cancel == null || cancel.isCancelled) return;
    cancel.cancel();
    _writing = false;
    _spoken = false;
    _spokenDone = null;
    _emit(ChatEvent(kind: 'stopped', session: _session, id: _reply, text: _shown, turns: ''));
  }

  /// Voice mode is a live session (`live_web.dart`); the chat shows what is said as the same events a typed turn has.
  @override
  void voice(bool on) {
    final own = voiceMode;
    if (own != null) {
      own(on, () => _emit(ChatEvent(kind: 'mode', session: _session, id: 0, text: 'text', turns: '')));
      _emit(ChatEvent(kind: 'mode', session: _session, id: 0, text: on ? 'voice' : 'text', turns: ''));
      return;
    }
    if (on) {
      unawaited(liveClient.start(_api));
    } else {
      liveClient.stop();
    }
  }

  String _heard = '', _said = '';
  int _voiceReply = 0;

  void _live(LiveEvent e) {
    switch (e) {
      case LiveHeard(:final text):
        _heard += text;
      case LiveSaid(:final text):
        _flushUser();
        if (_voiceReply == 0) {
          _voiceReply = ++_id;
          _emit(ChatEvent(kind: 'start', session: _session, id: _voiceReply, text: '', turns: ''));
        }
        _said += text;
        _emit(ChatEvent(kind: 'part', session: _session, id: _voiceReply, text: _said, turns: ''));
      case LiveTurnDone():
        _flushUser();
        _endReply('done');
      case LiveInterrupted():
        _endReply('stopped');
      case LiveClosed():
        _heard = '';
        _endReply('stopped');
        // voice mode is over, wherever the end came from
        _emit(ChatEvent(kind: 'mode', session: _session, id: 0, text: 'text', turns: ''));
      default:
    }
  }

  /// What the user said so far becomes their message, once her answer begins or the turn ends.
  void _flushUser() {
    final words = _heard.trim();
    _heard = '';
    if (words.isNotEmpty) _emit(ChatEvent(kind: 'user', session: _session, id: ++_id, text: words, turns: ''));
  }

  void _endReply(String kind) {
    if (_voiceReply != 0) _emit(ChatEvent(kind: kind, session: _session, id: _voiceReply, text: _said, turns: kind == 'done' ? _said : ''));
    _voiceReply = 0;
    _said = '';
  }

  @override
  void speak(String text) => speakAloud?.call(text);

  @override
  void newSession() {
    _history.clear();
    _images.clear();
    _summary = '';
    _summarized = 0;
    _session = _newSessionId();
    _started = _now();
    _stored = false;
    _title = '';
    _emit(ChatEvent(kind: 'session', session: _session, id: 0, text: '', turns: ''));
  }

  /// Opens a stored talk (`/sessions`): its turns become this chat's memory, as the hub's `open` did.
  @override
  void open(String id) => unawaited(_open(id));

  Future<void> _open(String id) async {
    final api = _api;
    if (api == null) return;
    final r = await api.get('/sessions');
    final all = r.ok && r.data is Map ? r.data as Map : null;
    final talk = all?[id];
    if (talk is! Map) return;
    final turns = (talk['turns'] as List? ?? const []).whereType<Map>().toList();
    _session = id;
    _started = (talk['started'] as num?)?.toInt() ?? _now();
    _stored = true;
    _title = '${talk['title'] ?? ''}';
    final kept = [for (final t in turns) if (t['role'] == 'user' || t['role'] == 'assistant') t];
    _history
      ..clear()
      ..addAll([for (final t in kept) {'role': '${t['role']}', 'content': '${t['text'] ?? ''}'}]);
    _images
      ..clear()
      ..addAll({for (final (i, t) in kept.indexed) if (t['image'] is String) i: t['image'] as String});
    _summary = '${talk['summary'] ?? ''}';
    _summarized = _summary.isEmpty ? 0 : ((talk['summarized'] as num?)?.toInt() ?? 0).clamp(0, _history.length);
    _emit(ChatEvent(kind: 'session', session: id, id: 0, text: '', turns: jsonEncode(turns)));
    final title = '${talk['title'] ?? ''}';
    if (title.isNotEmpty) _emit(ChatEvent(kind: 'title', session: id, id: 0, text: title, turns: ''));
  }
}

/// Past this many tokens a talk is summarized in the background (the server's `COMPACT_AT`).
const compactAt = 400000;

/// Whether the talk as sent (summary plus turns since it) passes [compactAt], at ~4 characters a token.
bool needsCompact(String summary, Iterable<Map<String, String>> turns) =>
    (summary.length + turns.fold(0, (n, t) => n + (t['content']?.length ?? 0))) ~/ 4 > compactAt;

int _now() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

/// A talk's key in `/sessions`, the shape the hub made: unique per conversation, never reused.
String _newSessionId() => 'sora-${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}';
