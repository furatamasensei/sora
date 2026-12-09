// The assistant card drawn by Flutter (its own small engine, entrypoint `assistCard` in main.dart) inside the system's
// assistant window (SoraSession.kt): the screen edges glow in the orb's colours, and a black glass card at the bottom
// shows the orb, Sora's status, what she heard and her reply. It holds no brain: the main engine's AssistBridge sends
// the view (`view`) and voice levels (`level`) through the session over `sora/card`.
import 'dart:math' as m;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/flutter_material.dart';
import '../../../app/locale_cubit.dart';
import '../../../l10n/l10n.dart';
import '../../../ui/voice/edge_glow.dart';
import '../../../ui/voice/voice_ring.dart';
import '../../chat/view/reply_text.dart';
import '../../chat/view/widgets/file_card.dart';
import '../../chat/view/widgets/plan_card.dart';

const _channel = MethodChannel('sora/card');

/// The orb's state for the card's state (`cardView` in assist_bridge.dart).
VoiceRingState cardRing(String? state) => switch (state) {
  'thinking' => VoiceRingState.processing,
  'speaking' => VoiceRingState.speaking,
  _ => VoiceRingState.listening,
};

/// Runs in the card engine: wires the channel; closing goes back to the session.
void runAssistCard() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    AssistCardApp(
      onClose: () => _channel.invokeMethod('close'),
      onType: (text) => _channel.invokeMethod('type', text),
      onOpenUrl: (url) => _channel.invokeMethod('openUrl', url),
      onCamera: () => _channel.invokeMethod('openCamera'),
      channel: _channel,
    ),
  );
}

class AssistCardApp extends StatefulWidget {
  const AssistCardApp({
    super.key,
    required this.onClose,
    required this.onType,
    this.onOpenUrl,
    this.onCamera,
    this.channel,
    this.initial = const {'state': 'listening'},
    this.locale,
  });
  final VoidCallback onClose;

  /// A message typed instead of spoken (the owner can't talk, e.g. in public).
  final ValueChanged<String> onType;
  final ValueChanged<String>? onOpenUrl;
  final VoidCallback? onCamera;
  final MethodChannel? channel;
  final Map<String, String> initial;

  /// The app's language; null reads the one picked in the app (tests pass it).
  final Locale? locale;

  @override
  State<AssistCardApp> createState() => _AssistCardAppState();
}

class _AssistCardAppState extends State<AssistCardApp> with SingleTickerProviderStateMixin {
  late Map<String, String> _view = widget.initial;
  // read every frame by the orb and the glow, so level updates repaint without rebuilding
  double _mic = 0, _voice = 0;
  bool _typing = false;
  int _opened = 0; // each card gets a fresh glow
  final _text = TextEditingController();
  final _scroll = ScrollController();
  bool _stickToBottom = true;
  // the card is its own engine: the language picked in the app is read from where LocaleCubit keeps it
  late final _locale = widget.locale ?? LocaleCubit().state;

  // opening and closing, like the system assistants: the edges light up with a flash, the card rises on a soft spring,
  // the orb pops in after it; closing plays it back quicker before the session ends
  late final _show = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
    reverseDuration: const Duration(milliseconds: 280),
  );
  late final _rise = CurvedAnimation(parent: _show, curve: Curves.easeOutBack, reverseCurve: Curves.easeInCubic);
  late final _slide = Tween(begin: const Offset(0, 0.35), end: Offset.zero).animate(_rise);
  late final _scale = Tween(begin: 0.92, end: 1.0).animate(_rise);
  late final _fade = CurvedAnimation(
    parent: _show,
    curve: const Interval(0, 0.45),
    reverseCurve: const Interval(0.3, 1),
  );
  late final _orb = CurvedAnimation(
    parent: _show,
    curve: const Interval(0.2, 1, curve: Curves.easeOutBack),
  );
  late final _content = CurvedAnimation(
    parent: _show,
    curve: const Interval(0.35, 1, curve: Curves.easeOut),
  );
  bool _closing = false;

  /// How lit the edges are: fades in with a short bright flash while opening, fades out while closing.
  double _glowLevel() {
    final t = _show.value;
    final flash = _show.status == AnimationStatus.forward ? 0.9 * m.sin(m.pi * t) : 0.0;
    final spoken = _view['state'] == 'speaking' ? m.max(_voice * 2.0, 0.35) : _voice * 2.0;
    return m.max(_mic, spoken).clamp(0.0, 1.0) + flash;
  }

  Future<void> _dismiss() async {
    if (_closing) return;
    _closing = true;
    await _show.reverse();
    _closing = false;
    widget.onClose();
  }

  @override
  void dispose() {
    _show.dispose();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_stickToBottom || !_scroll.hasClients) return;
      final target = _scroll.position.maxScrollExtent;
      if (target > _scroll.offset) _scroll.jumpTo(target);
    });
  }

  void _send(String text) {
    if (text.trim().isEmpty) return;
    widget.onType(text.trim());
    _text.clear();
  }

  @override
  void initState() {
    super.initState();
    widget.channel?.setMethodCallHandler((c) async {
      final a = (c.arguments as Map?)?.cast<String, Object?>() ?? const {};
      switch (c.method) {
        case 'view':
          final next = a.map((k, v) => MapEntry(k, '${v ?? ''}'));
          final prevReply = _view['reply'] ?? '';
          final nextReply = next['reply'] ?? '';
          if (nextReply.isEmpty || (prevReply.isNotEmpty && !nextReply.startsWith(prevReply))) {
            _stickToBottom = true;
          }
          setState(() => _view = next);
          if (nextReply != prevReply && nextReply.trim().isNotEmpty && _stickToBottom) {
            _scrollToBottom();
          }
        // a new card (this engine is kept between cards): back to voice
        case 'reset':
          _stickToBottom = true;
          setState(() {
            _typing = false;
            _opened++;
          });
          _text.clear();
          _closing = false;
          _show.forward(from: 0);
        // closing from outside (Back, the conversation ended): play the close first
        case 'dismiss':
          await _dismiss();
        // hidden by the system without a close (Home): the next card must not flash this one
        case 'hidden':
          _show.value = 0;
        case 'level':
          _mic = (a['mic'] as num?)?.toDouble() ?? 0;
          _voice = (a['voice'] as num?)?.toDouble() ?? 0;
      }
      return null;
    });
    widget.channel?.invokeMethod('ready'); // anything sent before this handler existed is sent again
    if (widget.channel == null) _show.value = 1; // tests: shown at once
  }

  @override
  Widget build(BuildContext context) {
    final note = _view['note'] ?? '', heard = _view['heard'] ?? '', reply = _view['reply'] ?? '';
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      color: Colors.transparent,
      locale: _locale,
      supportedLocales: appLocales,
      localizationsDelegates: flutterMaterialDelegates,
      theme: ThemeData(brightness: Brightness.dark, colorSchemeSeed: const Color(0xFF6750A4)),
      home: Builder(
        builder: (context) {
          final t = Theme.of(context).textTheme;
          final l = context.l10n;
          final status = note.isNotEmpty
              ? note
              : switch (_view['state']) {
                  'thinking' => l.shellThinking,
                  'speaking' => 'Sora',
                  _ => l.shellListening,
                };
          return Material(
            type: MaterialType.transparency,
            child: Stack(
              children: [
                // the screen's edges glow in the orb's colours while the card is open
                Positioned.fill(
                  child: IgnorePointer(
                    child: FadeTransition(
                      opacity: _show,
                      child: EdgeGlow(key: ValueKey(_opened), level: _glowLevel),
                    ),
                  ),
                ),
                // a tap above the card closes it, like other assistants
                Positioned.fill(
                  child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: _dismiss),
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: _AboveKeyboard(
                    child: GestureDetector(
                      onTap: () {}, // taps on the card stay on it
                      child: SlideTransition(
                        position: _slide,
                        child: ScaleTransition(
                          scale: _scale,
                          alignment: Alignment.bottomCenter,
                          child: FadeTransition(
                            opacity: _fade,
                            child: _Glass(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      // drawn at the app's size and scaled down: its halo blur is fixed in pixels, and at 44 it was cut off square
                                      SizedBox.square(
                                        dimension: 48,
                                        child: ScaleTransition(
                                          scale: _orb,
                                          child: FittedBox(
                                            child: VoiceRing(
                                              state: cardRing(_view['state']),
                                              level: () => _voice,
                                              size: 96,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: FadeTransition(
                                          opacity: _content,
                                          child: Text(status, style: t.titleMedium),
                                        ),
                                      ),
                                      IconButton(
                                        onPressed: () => setState(() => _typing = !_typing),
                                        tooltip: _typing ? l.shellCardSpeak : l.shellCardType,
                                        icon: Icon(_typing ? Icons.mic_none : Icons.keyboard_outlined),
                                      ),
                                      if (widget.onCamera != null)
                                        IconButton(
                                          onPressed: widget.onCamera,
                                          tooltip: l.chatLiveCamera,
                                          icon: const Icon(Icons.videocam_outlined),
                                        ),
                                      IconButton(onPressed: _dismiss, tooltip: l.shellCardClose, icon: const Icon(Icons.close)),
                                    ],
                                  ),
                                  if (heard.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 12),
                                      child: Text(heard, style: t.bodyMedium?.copyWith(color: Colors.white70)),
                                    ),
                                  if (reply.trim().isNotEmpty)
                                    ConstrainedBox(
                                      // the reply never pushes the card past half the screen, leaving room for OpenUI cards
                                      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.5),
                                      child: NotificationListener<ScrollNotification>(
                                        onNotification: (n) {
                                          if (n is ScrollUpdateNotification && n.dragDetails != null) {
                                            _stickToBottom = n.metrics.maxScrollExtent - n.metrics.pixels <= 24;
                                          } else if (n is ScrollEndNotification &&
                                              n.metrics.maxScrollExtent - n.metrics.pixels <= 24) {
                                            _stickToBottom = true;
                                          }
                                          return false;
                                        },
                                        child: SingleChildScrollView(
                                          controller: _scroll,
                                          padding: const EdgeInsets.only(top: 8, right: 12),
                                        child: ReplyText(
                                          reply,
                                          style: t.bodyLarge,
                                          cacheImages: false,
                                          onAction: (kind, value) {
                                            if (kind == 'send') widget.onType(value);
                                            if (kind == 'url') widget.onOpenUrl?.call(value);
                                          },
                                          planBuilder: (json) => PlanCard(json, nextUser: null, onAnswer: widget.onType),
                                          fileBuilder: (json) => FileCard(
                                            json,
                                            onOpen: (f) {
                                              if (f.url.isNotEmpty) widget.onOpenUrl?.call(f.url);
                                            },
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (_typing)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 12, right: 12),
                                      child: TextField(
                                        controller: _text,
                                        autofocus: true,
                                        minLines: 1,
                                        maxLines: 4,
                                        textInputAction: TextInputAction.send,
                                        onSubmitted: _send,
                                        decoration: InputDecoration(
                                          hintText: l.shellCardHint,
                                          filled: true,
                                          fillColor: Colors.white.withValues(alpha: 0.06),
                                          border: OutlineInputBorder(
                                            borderRadius: BorderRadius.circular(22),
                                            borderSide: BorderSide.none,
                                          ),
                                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                          suffixIcon: IconButton(
                                            onPressed: () => _send(_text.text),
                                            tooltip: l.shellCardSend,
                                            icon: const Icon(Icons.arrow_upward),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Black liquid glass: a dark, slightly see-through body with a sheen at the top and a light rim.
class _Glass extends StatelessWidget {
  const _Glass({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(28),
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xF2232328), Color(0xFA0A0A0D)],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Padding(padding: const EdgeInsets.fromLTRB(20, 16, 8, 20), child: child),
    ),
  );
}

/// Keeps the card above the keyboard. Only this reads the keyboard's height: read at the top, the whole card rebuilt
/// on every frame of the keyboard's slide (BUILD p50 15 ms, measured).
class _AboveKeyboard extends StatelessWidget {
  const _AboveKeyboard({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bottom = m.max(MediaQuery.paddingOf(context).bottom, MediaQuery.viewInsetsOf(context).bottom);
    return Padding(padding: EdgeInsets.fromLTRB(12, 12, 12, 12 + bottom), child: child);
  }
}
