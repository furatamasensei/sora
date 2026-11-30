// The chat on Sora's home: the conversation (newest at the bottom, lazy) and the composer. Only this listens to the
// chat cubit; a streaming reply rebuilds the list's visible rows, never the home page around it.
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../app/theme.dart';
import '../../../core/config.dart';
import '../../../core/widgets/keyboard_inset.dart';
import '../../../core/widgets/shimmer.dart';
import '../../../ui/voice/voice_ring.dart';
import '../../assistant/bloc/engine_cubit.dart';
import '../bloc/chat_cubit.dart';
import 'reply_text.dart';

class ChatView extends StatefulWidget {
  const ChatView({super.key, this.empty});

  /// Shown below the orb while the conversation has no messages (a greeting, or why Sora is not ready).
  final Widget? empty;

  @override
  State<ChatView> createState() => _ChatViewState();
}

/// The orb is Sora's face in the chat, like a contact's picture in iMessage: above the greeting while the chat is
/// empty, then beside her latest reply. When it changes place (the first reply, each new one) it flies there.
class _ChatViewState extends State<ChatView> with SingleTickerProviderStateMixin {
  final _stack = GlobalKey();
  final _emptySlot = GlobalKey();
  final _replySlot = GlobalKey();
  late final _fly = AnimationController(vsync: this, duration: const Duration(milliseconds: 520))
    ..addStatusListener((st) {
      if (st == AnimationStatus.completed) setState(() => _flight = null);
    });

  /// Where the orb was drawn last (global), the reply it sits by (-1 = the empty chat), and the flight in progress.
  Rect? _lastRect;
  int _at = -2;
  (Rect, Rect)? _flight;

  @override
  void dispose() {
    _fly.dispose();
    super.dispose();
  }

  Rect? _rectOf(GlobalKey k) {
    final box = k.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// After each layout: remember where the orb is, and fly it when it moved to another place.
  void _track(int at) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final to = _rectOf(at < 0 ? _emptySlot : _replySlot);
      if (at != _at && _at != -2 && _lastRect != null && to != null) {
        setState(() => _flight = (_lastRect!, to));
        _fly.forward(from: 0);
      }
      _at = at;
      if (to != null) _lastRect = to;
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: IgnoreKeyboard(
          child: Stack(
            key: _stack,
            children: [
              BlocBuilder<ChatCubit, ChatState>(
                buildWhen: (a, b) => a.messages != b.messages,
                builder: (context, s) {
                  final m = s.messages;
                  final latest = m.lastIndexWhere((x) => !x.fromUser);
                  _track(latest < 0 ? -1 : m[latest].id);
                  if (m.isEmpty) {
                    return Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox.square(
                            key: _emptySlot,
                            dimension: 120,
                            child: Opacity(opacity: _flight == null ? 1 : 0, child: const LiveOrb()),
                          ),
                          if (widget.empty != null) widget.empty!,
                        ],
                      ),
                    );
                  }
                  return ListView.builder(
                    // newest at the bottom and kept in view while it grows, unless the user scrolled up
                    reverse: true,
                    padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
                    itemCount: m.length,
                    itemBuilder: (context, i) {
                      final at = m.length - 1 - i;
                      final msg = m[at];
                      final question = msg.fromUser ? null : _questionBefore(m, at);
                      return _Row(
                        key: ValueKey('${msg.fromUser}-${msg.id}-$at'),
                        message: msg,
                        question: question,
                        orb: at == latest ? (key: _replySlot, visible: _flight == null) : null,
                      );
                    },
                  );
                },
              ),
              if (_flight != null)
                AnimatedBuilder(
                  animation: _fly,
                  builder: (context, _) {
                    final origin =
                        (_stack.currentContext?.findRenderObject() as RenderBox?)?.localToGlobal(Offset.zero) ??
                        Offset.zero;
                    final r = Rect.lerp(
                      _flight!.$1,
                      _flight!.$2,
                      Curves.easeInOutCubic.transform(_fly.value),
                    )!.shift(-origin);
                    return Positioned.fromRect(
                      rect: r,
                      child: const IgnorePointer(child: LiveOrb()),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
      const KeyboardInset(child: _Composer()),
    ],
  );

  static String? _questionBefore(List<ChatMessage> m, int i) {
    for (var j = i - 1; j >= 0; j--) {
      if (m[j].fromUser) return m[j].text;
    }
    return null;
  }
}

/// The live orb (Sora's state and voice), drawn at the app's size and scaled to its box: its halo blur is fixed in
/// pixels and was cut off square when drawn small.
class LiveOrb extends StatelessWidget {
  const LiveOrb({super.key});

  @override
  Widget build(BuildContext context) => BlocSelector<EngineCubit, EngineState, VoiceRingState>(
    selector: (s) => s.ringState,
    builder: (context, ring) => FittedBox(
      child: VoiceRing(state: ring, level: context.read<EngineCubit>().engine.voiceLevel, size: 96),
    ),
  );
}

class _Row extends StatelessWidget {
  const _Row({super.key, required this.message, this.question, this.orb});
  final ChatMessage message;
  final String? question;

  /// Sora's latest reply carries the orb beside it.
  final ({GlobalKey key, bool visible})? orb;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final m = message;
    final wide = MediaQuery.sizeOf(context).width >= wideLayout;
    final maxW = wide ? 640.0 : MediaQuery.sizeOf(context).width * 0.82;
    if (m.fromUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          constraints: BoxConstraints(maxWidth: maxW),
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(color: t.colorScheme.primaryContainer, borderRadius: BorderRadius.circular(20)),
          child: SelectableText(
            m.text,
            style: t.textTheme.bodyLarge?.copyWith(color: t.colorScheme.onPrimaryContainer),
          ),
        ),
      );
    }
    final waiting = m.status == ReplyStatus.writing && m.text.isEmpty;
    final face = orb;
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: wide ? 760 : double.infinity),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // every reply keeps the orb's column, so the texts line up; only the latest shows it
              SizedBox(
                width: 36,
                child: face == null
                    ? null
                    : SizedBox.square(
                        key: face.key,
                        dimension: 30,
                        child: Opacity(opacity: face.visible ? 1 : 0, child: const LiveOrb()),
                      ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (waiting)
                      Shimmer(child: Text(m.activity.isEmpty ? 'Berpikir…' : m.activity, style: t.textTheme.bodyLarge))
                    else if (m.status == ReplyStatus.failed)
                      Text(m.text, style: t.textTheme.bodyLarge?.copyWith(color: t.colorScheme.error))
                    else
                      ReplyText(m.text, style: t.textTheme.bodyLarge),
                    if (m.status == ReplyStatus.stopped)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          'Dihentikan',
                          style: t.textTheme.labelSmall?.copyWith(color: t.colorScheme.outline),
                        ),
                      ),
                    if (m.status == ReplyStatus.failed && question != null)
                      TextButton.icon(
                        onPressed: () => context.read<ChatCubit>().send(question!),
                        icon: const Icon(TablerIcons.refresh, size: 18),
                        label: const Text('Kirim ulang'),
                      ),
                    if ((m.status == ReplyStatus.done || m.status == ReplyStatus.stopped) && m.text.isNotEmpty)
                      _Actions(message: m),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Copy and read aloud under a finished reply.
class _Actions extends StatelessWidget {
  const _Actions({required this.message});
  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Salin',
          visualDensity: VisualDensity.compact,
          icon: Icon(TablerIcons.copy, size: 18, color: c),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: message.text));
            ScaffoldMessenger.of(context)
                .showSnackBar(const SnackBar(content: Text('Disalin'), duration: Duration(seconds: 1)));
          },
        ),
        for (final (r, icon, filled, tip) in const [
          ('up', TablerIcons.thumbUp, TablerIcons.thumbUpFilled, 'Bagus'),
          ('down', TablerIcons.thumbDown, TablerIcons.thumbDownFilled, 'Kurang tepat'),
        ])
          IconButton(
            tooltip: tip,
            visualDensity: VisualDensity.compact,
            icon: Icon(message.rating == r ? filled : icon, size: 18, color: c),
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              final ok = await context.read<ChatCubit>().rate(message, r);
              messenger.showSnackBar(
                SnackBar(
                  content: Text(ok ? 'Terima kasih atas masukannya' : 'Masukan belum terkirim, coba lagi nanti'),
                  duration: const Duration(seconds: 2),
                ),
              );
            },
          ),
        IconButton(
          tooltip: 'Bacakan',
          visualDensity: VisualDensity.compact,
          icon: Icon(TablerIcons.volume, size: 18, color: c),
          onPressed: () => context.read<ChatCubit>().speak(message.text),
        ),
      ],
    );
  }
}

/// The text field, send (stop while Sora writes) and the mic for voice mode.
class _Composer extends StatefulWidget {
  const _Composer();

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _send() {
    final cubit = context.read<ChatCubit>();
    if (_text.text.trim().isEmpty || cubit.state.writing) return;
    cubit.send(_text.text);
    _text.clear();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 4, 6, 4),
              decoration: BoxDecoration(
                color: t.colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(28),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _text,
                      minLines: 1,
                      maxLines: 5,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: const InputDecoration(hintText: 'Tanya Sora', border: InputBorder.none),
                    ),
                  ),
                  BlocSelector<ChatCubit, ChatState, bool>(
                    selector: (s) => s.writing,
                    builder: (context, writing) => Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Mode suara',
                          icon: const Icon(TablerIcons.microphone),
                          onPressed: () => context.read<ChatCubit>().setVoice(true),
                        ),
                        writing
                            ? IconButton.filled(
                                style: strongAction,
                                tooltip: 'Hentikan',
                                icon: const Icon(TablerIcons.playerStopFilled),
                                onPressed: context.read<ChatCubit>().stop,
                              )
                            : IconButton.filled(
                                style: strongAction,
                                tooltip: 'Kirim',
                                icon: const Icon(TablerIcons.arrowUp),
                                onPressed: _send,
                              ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
