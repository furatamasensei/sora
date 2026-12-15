// The chat on Sora's home: the conversation (newest at the bottom, lazy) and the composer. Only this listens to the
// chat cubit; a streaming reply rebuilds the list's visible rows, never the home page around it.
import '../../integrations/view/widgets/tool_tile.dart';
import '../../../core/platform.dart';

import 'dart:async';
import 'dart:math' show max, min;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_micro_interactions/flutter_micro_interactions.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/theme.dart';
import '../../../core/config.dart';
import '../../../core/layout/window_size.dart';
import '../../../core/widgets/edge_fade.dart';
import '../../../core/widgets/keyboard_inset.dart';
import '../../../core/widgets/shimmer.dart';
import '../../../l10n/l10n.dart';
import '../../../l10n/native_text.dart';
import '../../../ui/voice/mic_waveform.dart';
import '../../../ui/voice/voice_ring.dart';
import '../../assistant/bloc/engine_cubit.dart';
import '../../onboarding/view/voice_offer_page.dart';
import '../../viewer/viewer_cubit.dart';
import '../bloc/chat_cubit.dart';
import '../data/chat_bridge.dart';
import 'reply_text.dart';
import 'slash_commands.dart';
import 'widgets/file_card.dart';
import 'widgets/picture_coming.dart';
import 'widgets/link_chip.dart';
import 'widgets/plan_card.dart';

const _chatColumnMaxWidth = 760.0;

class ChatView extends StatefulWidget {
  const ChatView({super.key, this.empty});

  /// Shown below the orb while the conversation has no messages (a greeting, or why Sora is not ready).
  final Widget? empty;

  @override
  State<ChatView> createState() => _ChatViewState();
}

/// The orb waits above the greeting in an empty chat; the conversation replaces both with the first message.
class _ChatViewState extends State<ChatView> {
  /// The conversation's scroll (reversed: 0 = the newest message), and whether the user is more than a screen above
  /// it (shows the jump-to-bottom button).
  final _scroll = ScrollController();
  final _away = ValueNotifier(false);

  /// Whether content is scrolled under the top / bottom edge: each edge's fade shows only then (at rest, none).
  final _edges = ValueNotifier((top: false, bottom: false));

  bool _edge(ScrollMetrics m) {
    // reversed list: the leading edge is the bottom (newest), the trailing one the top (older messages)
    final e = scrolledUnder(m);
    _edges.value = (top: e.end, bottom: e.start);
    return false;
  }

  String _seenSession = '';
  int _initialCount = 0;

  /// How many of the conversation's turns are built: its newest page, and a page more each time the user scrolls
  /// up (the hub sends the talk whole, so older messages cost nothing but their rows).
  int _shown = _turns;
  static const _turns = 40;
  final Set<String> _animatedKeys = {};

  @override
  void initState() {
    super.initState();
    final s = context.read<ChatCubit>().state;
    _seenSession = s.session;
    _initialCount = s.messages.length;
    // well above the newest message: 1.5 screens, and never less than 800 dp (the keyboard leaves a short screen)
    _scroll.addListener(() => _away.value = _scroll.offset > max(_scroll.position.viewportDimension * 1.5, 800));
  }

  /// The jump-to-newest button, faded and shrunk away when not `shown`.
  Widget _jump(bool shown) => IgnorePointer(
    ignoring: !shown,
    child: AnimatedOpacity(
      opacity: shown ? 1 : 0,
      duration: const Duration(milliseconds: 200),
      child: AnimatedScale(
        scale: shown ? 1 : 0.8,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        child: Center(
          child: IconButton.filledTonal(tooltip: context.l10n.chatJumpToNewest, onPressed: _toBottom, icon: const Icon(TablerIcons.arrowDown, size: 20)),
        ),
      ),
    ),
  );

  /// Back to the newest message: far up, a jump to a screen above it first, so the glide does not build every message
  /// in between.
  void _toBottom() {
    final vp = _scroll.position.viewportDimension;
    if (_scroll.offset > vp * 3) _scroll.jumpTo(vp);
    _scroll.animateTo(0, duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic);
  }

  ChatCubit? _chat;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _chat = context.read<ChatCubit>();
    // another page opened over the chat: voice mode ends, as when leaving the app (ModalRoute.of rebuilds on it)
    if (ModalRoute.of(context)?.isCurrent == false && _chat!.state.voice) {
      _chat!.stop();
      _chat!.setVoice(false);
    }
  }

  @override
  void dispose() {
    // the chat itself left (no context lookups in dispose)
    if (_chat case final c? when c.state.voice) {
      c.stop();
      c.setVoice(false);
    }
    _scroll.dispose();
    _away.dispose();
    _edges.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BlocSelector<ChatCubit, ChatState, bool>(
    selector: (s) => s.voice,
    // back in voice mode ends voice mode, it does not leave the app
    builder: (context, voice) => PopScope(
      canPop: !voice,
      onPopInvokedWithResult: (popped, _) {
        if (popped || !voice) return;
        final chat = context.read<ChatCubit>();
        chat.stop();
        chat.setVoice(false);
      },
      child: _body(context),
    ),
  );

  Widget _body(BuildContext context) => Column(
    children: [
      Expanded(
        child: IgnoreKeyboard(
          child: Stack(
            children: [
              BlocConsumer<ChatCubit, ChatState>(
                // another conversation opens at its newest message, without the button left from the last one
                // another conversation, or the user's own new message: at the newest message, no button
                listenWhen: (a, b) => a.session != b.session || (b.messages.length > a.messages.length && b.messages.isNotEmpty && b.messages.last.fromUser),
                listener: (context, s) {
                  if (s.session != _seenSession) {
                    _seenSession = s.session;
                    _initialCount = s.messages.length;
                    _shown = _turns;
                    _animatedKeys.clear();
                    if (_scroll.hasClients) _scroll.jumpTo(0);
                  } else {
                    if (_scroll.hasClients && _scroll.offset > 0) _toBottom();
                  }
                  _away.value = false;
                  if (s.messages.isEmpty) _edges.value = (top: false, bottom: false); // no list, nothing under an edge
                },
                buildWhen: (a, b) => a.messages != b.messages,
                builder: (context, s) {
                  final m = s.messages;
                  return AnimatedSwitcher(
                    duration: const Duration(milliseconds: 280),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, anim) => FadeTransition(
                      opacity: anim,
                      child: ScaleTransition(scale: Tween(begin: 0.97, end: 1.0).animate(anim), child: child),
                    ),
                    child: m.isEmpty
                        ? Center(
                            key: const ValueKey('empty'),
                            // scrolls when the keyboard and the command list leave little room
                            child: SingleChildScrollView(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const SizedBox.square(dimension: 120, child: LiveOrb()),
                                  if (widget.empty != null) widget.empty!,
                                ],
                              ),
                            ),
                          )
                        : NotificationListener<ScrollMetricsNotification>(
                            key: const ValueKey('list'),
                            // the list grew or shrank without a scroll (a new message, the keyboard)
                            onNotification: (n) => _edge(n.metrics),
                            child: NotificationListener<ScrollNotification>(
                              // older messages arrive 600 dp before the top of what is built
                              onNotification: (n) {
                                if (n.metrics.extentAfter < 600 && _shown < m.length) {
                                  setState(() => _shown = min(_shown + _turns, m.length));
                                }
                                return _edge(n.metrics);
                              },
                              child: ListView.builder(
                                controller: _scroll,
                                // newest at the bottom and kept in view while it grows, unless the user scrolled up
                                reverse: true,
                                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                                itemCount: min(m.length, _shown),
                                itemBuilder: (context, i) {
                                  final at = m.length - 1 - i;
                                  final msg = m[at];
                                  final rowKey = '${msg.fromUser}-${msg.id}-$at';
                                  final animate = at >= _initialCount && !_animatedKeys.contains(rowKey);
                                  return Center(
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(maxWidth: _chatColumnMaxWidth),
                                      child: _Row(
                                        key: ValueKey(rowKey),
                                        message: msg,
                                        question: msg.fromUser ? null : _questionBefore(m, at),
                                        nextUser: msg.fromUser ? null : _nextUser(m, at),
                                        // a reply that arrived in this session: its file card opens the panel once
                                        live: !msg.fromUser && at >= _initialCount,
                                        animate: animate,
                                        onAnimated: () => _animatedKeys.add(rowKey),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                  );
                },
              ),
              // content fades out under the app bar and above the composer (painted over a solid page: no layer)
              ValueListenableBuilder(
                valueListenable: _edges,
                builder: (context, e, _) => EdgeFade(top: true, shown: e.top),
              ),
              ValueListenableBuilder(
                valueListenable: _edges,
                builder: (context, e, _) => EdgeFade(top: false, shown: e.bottom),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 12,
                child: ValueListenableBuilder(
                  valueListenable: _away,
                  builder: (context, far, _) => BlocSelector<ChatCubit, ChatState, bool>(
                    // never over an empty chat
                    selector: (s) => s.messages.isNotEmpty,
                    builder: (context, any) => _jump(far && any),
                  ),
                ),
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

  /// The owner's first turn after the reply at [i] (a plan's answer, or what expired it).
  static String? _nextUser(List<ChatMessage> m, int i) {
    for (var j = i + 1; j < m.length; j++) {
      if (m[j].fromUser) return m[j].text;
    }
    return null;
  }
}

/// A reply still arriving, as plain text for [StreamingText]: its blocks left out and the markdown marks dropped (they
/// are drawn once the reply is done).
String _streamingPlain(String t) => splitReply(t).text
    .split('\n')
    .map((l) => l.replaceFirst(RegExp(r'^#+\s*'), '').replaceFirstMapped(RegExp(r'^(\s*)[-*]\s+'), (m) => '${m[1]}• '))
    .join('\n')
    .replaceAll('**', '')
    .replaceAll('`', '');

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
  const _Row({super.key, required this.message, this.question, this.nextUser, this.live = false, this.animate = false, this.onAnimated});
  final ChatMessage message;
  final String? question;

  /// The owner's first turn after a reply (a plan's answer, or what expired it).
  final String? nextUser;

  /// The reply arrived in this session (not a restored conversation).
  final bool live;

  final bool animate;
  final VoidCallback? onAnimated;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final m = message;
    final wide = MediaQuery.sizeOf(context).width >= wideLayout;
    final maxW = wide ? 640.0 : MediaQuery.sizeOf(context).width * 0.82;
    if (m.fromUser) {
      final a = m.attachment;
      return _MessageEntrance(
        animate: animate,
        onAnimated: onAnimated,
        child: Align(
          alignment: Alignment.centerRight,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxW),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (a != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: a.isImage
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: Image.memory(a.bytes, height: 180, fit: BoxFit.cover, cacheHeight: 540),
                          )
                        : _FileChip(a),
                  )
                else if (m.imageId case final id?)
                  Padding(padding: const EdgeInsets.only(top: 6), child: _StoredPhoto(id)),
                Container(
                  margin: const EdgeInsets.only(top: 20, bottom: 4),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(color: t.colorScheme.primaryContainer, borderRadius: BorderRadius.circular(20)),
                  child: SelectionArea(
                    child: Text.rich(
                      // a plan's answer is a marker with core's results after it: shown as its two words only; a
                      // pasted link is a chip with its title
                      linkedText(
                        _bubbleText(context, m.text),
                        t.textTheme.bodyLarge?.copyWith(color: t.colorScheme.onPrimaryContainer),
                        context.read<ChatCubit>().linkTitle,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final waiting = m.status == ReplyStatus.writing && m.text.isEmpty;
    return _MessageEntrance(
      animate: animate,
      onAnimated: onAnimated,
      child: Align(
        alignment: Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: wide ? 720 : double.infinity),
          child: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topLeft,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    layoutBuilder: (cur, prev) => Stack(alignment: Alignment.topLeft, children: [...prev, ?cur]),
                    child: waiting && (m.activity == 'activity.picture' || m.activity == 'activity.slides')
                        // a picture or a deck being made: the place it will fill, shimmering, no text
                        ? KeyedSubtree(
                            key: ValueKey('wait-${m.activity}'),
                            child: m.activity == 'activity.slides' ? const DeckComing() : const PictureComing(),
                          )
                        : waiting
                        ? Row(
                            key: ValueKey('wait-${m.activity}'),
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // an integration step shows its tool, like the Integrasi page
                              if (_integrationOf(m.activity) case final id?) ...[ToolIcon(id: id, size: 24), const SizedBox(width: 8)],
                              // the voice mode's own orb in its thinking spin
                              SizedBox.square(
                                dimension: 26,
                                child: FittedBox(
                                  child: VoiceRing(state: VoiceRingState.processing, level: () => 0.0, size: 96),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Flexible(
                                // a tool at work is a chip with its running timer; plain thinking stays a line
                                child: m.activity.isEmpty
                                    ? Shimmer(child: Text(context.l10n.chatThinking, style: t.textTheme.bodyLarge))
                                    : ToolCallChip(label: nativeText(context.l10n, m.activity), status: MicroStatus.loading),
                              ),
                            ],
                          )
                        : m.status == ReplyStatus.failed
                        ? Text(
                            nativeText(context.l10n, m.text),
                            key: const ValueKey('failed'),
                            style: t.textTheme.bodyLarge?.copyWith(color: t.colorScheme.error),
                          )
                        // while it arrives (typed or spoken), new words fade in; once done, the markdown and blocks
                        // take over. One key for both: the switcher swaps them in place, no cross-fade
                        : m.status == ReplyStatus.writing
                        ? KeyedSubtree(
                            key: const ValueKey('reply'),
                            child: StreamingText(
                              text: _streamingPlain(m.text),
                              style: t.textTheme.bodyLarge,
                              // the server already streams the words as the model writes them: each fades in as it
                              // arrives, never queued behind the one before (a queue fell seconds behind, its last
                              // lines, the part in view, still dark)
                              wordDelay: Duration.zero,
                            ),
                          )
                        : ReplyText(
                            m.text,
                            key: const ValueKey('reply'),
                            style: t.textTheme.bodyLarge,
                            // the UI block's taps: a message to Sora, or a link in the browser
                            onAction: (kind, value) =>
                                kind == 'url' ? launchUrl(Uri.parse(value), mode: LaunchMode.externalApplication) : context.read<ChatCubit>().send(value),
                            planBuilder: (json) => PlanCard(json, nextUser: nextUser, onAnswer: context.read<ChatCubit>().send),
                            fileBuilder: (json) => FileCard(json, live: live, onOpen: (file) => _openFile(context, file)),
                          ),
                  ),
                ),
                _SmoothReveal(
                  shown: m.status == ReplyStatus.stopped,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(context.l10n.chatStopped, style: t.textTheme.labelSmall?.copyWith(color: t.colorScheme.outline)),
                  ),
                ),
                _SmoothReveal(
                  shown: m.status == ReplyStatus.failed && question != null,
                  child: TextButton.icon(
                    onPressed: question == null ? null : () => context.read<ChatCubit>().send(question!),
                    icon: const Icon(TablerIcons.refresh, size: 18),
                    label: Text(context.l10n.chatResend),
                  ),
                ),
                // while she writes, the newest line and her status sit above the bottom fade (`EdgeFade`) instead of
                // under it; the action row takes that room once she is done
                _SmoothReveal(
                  shown: m.status == ReplyStatus.writing,
                  child: const SizedBox(height: fadeHeight),
                ),
                _SmoothReveal(
                  shown: m.memories.isNotEmpty,
                  child: _Remembered(facts: m.memories),
                ),
                _SmoothReveal(
                  shown: (m.status == ReplyStatus.done || m.status == ReplyStatus.stopped) && m.text.isNotEmpty,
                  child: _Actions(message: m),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Fades and slides in a newly arriving message once when mounted.
class _MessageEntrance extends StatefulWidget {
  const _MessageEntrance({required this.animate, this.onAnimated, required this.child});
  final bool animate;
  final VoidCallback? onAnimated;
  final Widget child;

  @override
  State<_MessageEntrance> createState() => _MessageEntranceState();
}

class _MessageEntranceState extends State<_MessageEntrance> with SingleTickerProviderStateMixin {
  AnimationController? _c;
  Animation<double>? _curve;
  Animation<Offset>? _slide;

  @override
  void initState() {
    super.initState();
    if (!widget.animate) return;
    widget.onAnimated?.call();
    _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 240))..forward();
    _curve = CurvedAnimation(parent: _c!, curve: Curves.easeOutCubic);
    _slide = Tween(begin: const Offset(0, 0.14), end: Offset.zero).animate(_curve!);
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_curve == null || _slide == null) return widget.child;
    return FadeTransition(
      opacity: _curve!,
      child: SlideTransition(position: _slide!, child: widget.child),
    );
  }
}

/// Smoothly expands/collapses, fades, and optionally slides a child without popping or snapping.
class _SmoothReveal extends StatefulWidget {
  const _SmoothReveal({required this.shown, required this.child, this.slideBegin = Offset.zero, this.axisAlignment = -1.0, this.centered = false});

  final bool shown;
  final Widget? child;
  final Offset slideBegin;
  final double axisAlignment;
  final bool centered; // across: the start of the column by default, like everything in a reply

  @override
  State<_SmoothReveal> createState() => _SmoothRevealState();
}

class _SmoothRevealState extends State<_SmoothReveal> with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  late final CurvedAnimation _curve;
  Widget? _cachedChild;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
      reverseDuration: const Duration(milliseconds: 200),
      value: widget.shown ? 1.0 : 0.0,
    );
    _curve = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    if (widget.shown && widget.child != null) _cachedChild = widget.child;
    _c.addStatusListener((s) {
      if (s == AnimationStatus.dismissed && !widget.shown && mounted) {
        setState(() => _cachedChild = null);
      }
    });
  }

  @override
  void didUpdateWidget(_SmoothReveal old) {
    super.didUpdateWidget(old);
    if (widget.child != null && (widget.shown || _cachedChild != null)) {
      _cachedChild = widget.child;
    }
    if (widget.shown != old.shown) {
      widget.shown ? _c.forward() : _c.reverse();
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_c.isDismissed && !widget.shown) return const SizedBox.shrink();
    final content = (widget.shown ? widget.child : null) ?? _cachedChild;
    if (content == null) return const SizedBox.shrink();
    return SizeTransition(
      sizeFactor: _curve,
      alignment: AlignmentDirectional(widget.centered ? 0 : -1, widget.axisAlignment),
      child: FadeTransition(
        opacity: _curve,
        child: widget.slideBegin == Offset.zero
            ? content
            : SlideTransition(
                position: Tween(begin: widget.slideBegin, end: Offset.zero).animate(_curve),
                child: content,
              ),
      ),
    );
  }
}

/// A photo the user sent in a reopened conversation, fetched by its stored id (nothing when it cannot be read).
class _StoredPhoto extends StatelessWidget {
  const _StoredPhoto(this.id);
  final String id;

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: context.read<ChatCubit>().image(id),
    builder: (context, snap) => ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: switch (snap) {
        AsyncSnapshot(:final data?) => Image.memory(data, height: 180, fit: BoxFit.cover, cacheHeight: 540),
        AsyncSnapshot(connectionState: ConnectionState.done) => const SizedBox.shrink(),
        _ => ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHigh, child: const SizedBox(width: 135, height: 180)),
      },
    ),
  );
}

/// A file attachment: its kind's icon and name.
class _FileChip extends StatelessWidget {
  const _FileChip(this.a, {this.onRemove});
  final Attachment a;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => InputChip(
    avatar: Icon(a.mime == 'application/pdf' ? TablerIcons.fileTypePdf : TablerIcons.file, size: 18),
    label: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 200),
      child: Text(a.name, overflow: TextOverflow.ellipsis),
    ),
    onDeleted: onRemove,
  );
}

/// What Sora kept about the owner during this reply: its own line under the reply, never inside her words; a tap
/// opens Memory, where it can be changed or forgotten.
class _Remembered extends StatelessWidget {
  const _Remembered({required this.facts});
  final List<String> facts;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final muted = t.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(
        color: t.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push('/memory'),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                Icon(TablerIcons.bulb, size: 18, color: t.colorScheme.primary),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Text(context.l10n.chatMemoryUpdated, style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.primary)),
                      for (final f in facts)
                        Text(f, style: t.textTheme.bodySmall?.copyWith(color: muted), maxLines: 2, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
                Icon(TablerIcons.chevronRight, size: 16, color: muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// True when the reply's UI block draws a picture Sora made (`Image("att:…")`).
bool _drawsPicture(String text) => text.contains('Image("att:');

/// Copy, rate and read aloud under a finished reply.
class _Actions extends StatelessWidget {
  const _Actions({required this.message});
  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = Theme.of(context).colorScheme.onSurfaceVariant;
    return Transform.translate(
      offset: const Offset(-8, 0),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: l.chatCopy,
            visualDensity: VisualDensity.compact,
            icon: Icon(TablerIcons.copy, size: 18, color: c),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: splitReply(message.text).text)); // the words, not the UI markup
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.chatCopied), duration: const Duration(seconds: 1)));
            },
          ),
          for (final (r, icon, filled, tip) in [
            ('up', TablerIcons.thumbUp, TablerIcons.thumbUpFilled, l.chatRateUp),
            ('down', TablerIcons.thumbDown, TablerIcons.thumbDownFilled, l.chatRateDown),
          ])
            IconButton(
              tooltip: tip,
              visualDensity: VisualDensity.compact,
              icon: Icon(message.rating == r ? filled : icon, size: 18, color: c),
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                final ok = await context.read<ChatCubit>().rate(message, r);
                messenger.showSnackBar(SnackBar(content: Text(ok ? l.chatRatedThanks : l.chatRateFailed), duration: const Duration(seconds: 2)));
              },
            ),
          // a reply that draws a picture is read with the eyes; no read-aloud button under it
          if (!_drawsPicture(message.text))
            IconButton(
              tooltip: l.chatSpeak,
              visualDensity: VisualDensity.compact,
              icon: Icon(TablerIcons.volume, size: 18, color: c),
              onPressed: () => context.read<ChatCubit>().speak(message.text),
            ),
        ],
      ),
    );
  }
}

/// The text field with an attachment button, send (stop while Sora writes) and the mic for voice mode.
class _Composer extends StatefulWidget {
  const _Composer();

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  final _text = TextEditingController();
  Attachment? _attached;

  /// The commands for what is typed after "/" (none once a space is typed: the command is chosen).
  List<SlashCommand> get _suggestions {
    final t = _text.text;
    if (!t.startsWith('/') || t.contains(' ')) return const [];
    return matchingCommands(t.substring(1), phone: isAndroid);
  }

  StreamSubscription<String>? _voiceEnds;

  @override
  void initState() {
    super.initState();
    _text.addListener(_typed);
    // a live voice session (browser) that never started, or stopped by itself: the chat is back in text mode
    _voiceEnds = context.read<EngineCubit>().engine.voiceEnds.listen((why) {
      if (!mounted) return;
      final l = context.l10n;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(why == 'unavailable' ? l.voiceUnavailable : l.voiceEnded)));
    });
  }

  String _lastText = '';

  /// Only the "/" list depends on the typing: rebuild when it may change.
  void _typed() {
    final t = _text.text;
    if ((t.startsWith('/') || _lastText.startsWith('/')) && t != _lastText) setState(() {});
    _lastText = t;
    _fit();
  }

  /// One field, moved between the button row and the full-width line above it (keeps focus and caret).
  // keeps the field (and its focus) when it moves between the row and the line above it. A new one each time voice
  // mode ends: the old field may still be fading out of the row's switcher, and one key in two places throws.
  var _fieldKey = GlobalKey();
  bool _wasVoice = false;
  bool _wide = false;
  bool _leftWide = false;
  double _slotWidth = 0;

  /// Text that no longer fits on one line beside the buttons goes above them, as wide as the composer.
  void _fit() {
    if (_slotWidth <= 0) return;
    final p = TextPainter(
      text: TextSpan(text: _text.text, style: Theme.of(context).textTheme.bodyLarge),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: _slotWidth - 3); // the caret's margin, as RenderEditable reserves it
    final wide = p.computeLineMetrics().length > 1;
    p.dispose();
    if (wide == _wide) return;
    setState(() => _wide = wide);
    _leftWide = !wide; // only the move back from above slides; the first build and the voice switch do not
    if (_leftWide) WidgetsBinding.instance.addPostFrameCallback((_) => _leftWide = false);
  }

  void _pickCommand(SlashCommand c) {
    if (c.app) {
      context.read<ChatCubit>().newChat(); // `/baru`: the app's own, nothing sent to Sora
      _text.clear();
      return;
    }
    // the command goes into the field as text, the cursor after it, ready for the rest of the message
    final v = '/${c.name} ';
    _text.value = TextEditingValue(
      text: v,
      selection: TextSelection.collapsed(offset: v.length),
    );
  }

  /// The largest file sent to Sora (the model reads it whole).
  static const _maxBytes = 15 * 1024 * 1024;

  @override
  void dispose() {
    _voiceEnds?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _send() {
    final cubit = context.read<ChatCubit>();
    final a = _attached;
    final typed = _text.text.trim();
    if ((typed.isEmpty && a == null) || cubit.state.writing) return;
    final l = context.l10n;
    cubit.send(
      typed.isNotEmpty
          ? _text.text
          : a!.isImage
          ? l.chatLookAtPhoto
          : l.chatLookAtFile,
      attachment: a,
    );
    _text.clear();
    setState(() => _attached = null);
  }

  /// A computer's keyboard: Enter sends, Shift+Enter breaks the line, Esc stops a reply (or clears what is typed).
  KeyEventResult _keys(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.escape) {
      _escape();
      return KeyEventResult.handled;
    }
    if (k != LogicalKeyboardKey.enter && k != LogicalKeyboardKey.numpadEnter) return KeyEventResult.ignored;
    // the IME is still turning what was typed into a word: Enter picks the word, it does not send
    if (!_text.value.composing.isCollapsed) return KeyEventResult.ignored;
    if (HardwareKeyboard.instance.isShiftPressed) return KeyEventResult.ignored;
    _send();
    return KeyEventResult.handled;
  }

  void _escape() {
    final cubit = context.read<ChatCubit>();
    if (cubit.state.writing) {
      cubit.stop();
      return;
    }
    if (_text.text.isNotEmpty) {
      _text.clear();
      return;
    }
    if (_attached != null) setState(() => _attached = null);
  }

  Future<void> _startVoice() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final chat = context.read<ChatCubit>();
    final messenger = ScaffoldMessenger.of(context);
    final denied = context.l10n.engineBlockedMic;
    final engine = context.read<EngineCubit>().engine;
    // the mic is asked for here, when voice needs it; refused, the chat stays in text mode
    if (!await engine.ensureMic()) {
      messenger.showSnackBar(SnackBar(content: Text(denied)));
      return;
    }
    if (!mounted) return;
    // the first voice use on this install: offer to record the owner's voice, once ("Later" keeps voice mode)
    // (a browser tab keeps no voiceprint)
    final record = isWeb ? null : await offerVoiceRecording(context, engine);
    if (record == true) {
      engine.startEnroll(); // home's setup page takes over the recording
      return;
    }
    chat.setVoice(true);
  }

  void _stopVoice() {
    final cubit = context.read<ChatCubit>();
    cubit.stop();
    cubit.setVoice(false);
  }

  void _openLiveCamera(bool fromVoice) => context.push(fromVoice ? '/camera?voice=1' : '/camera');

  Future<void> _pick() async {
    final l = context.l10n;
    final source = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(leading: const Icon(TablerIcons.photo), title: Text(l.chatPhotoFromGallery), onTap: () => Navigator.pop(context, 'gallery')),
            // a computer has no camera picker
            if (isAndroid) ListTile(leading: const Icon(TablerIcons.camera), title: Text(l.chatTakePhoto), onTap: () => Navigator.pop(context, 'camera')),
            ListTile(leading: const Icon(TablerIcons.file), title: Text(l.chatFileOrPdf), onTap: () => Navigator.pop(context, 'file')),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    final a = await (source == 'file' ? _file() : _photo(source == 'camera' ? ImageSource.camera : ImageSource.gallery));
    if (!mounted || a == null) return;
    if (a.bytes.length > _maxBytes) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.l10n.chatFileTooLarge)));
      return;
    }
    setState(() => _attached = a);
  }

  static Future<Attachment?> _photo(ImageSource source) async {
    // a phone photo is several MB: 1600 px is plenty to read a receipt
    final x = await ImagePicker().pickImage(source: source, maxWidth: 1600, maxHeight: 1600, imageQuality: 85);
    if (x == null) return null;
    return Attachment(name: x.name, mime: x.mimeType ?? _mimeOf(x.name), bytes: await x.readAsBytes());
  }

  static Future<Attachment?> _file() async {
    final f = (await FilePicker.pickFiles()).firstOrNull;
    if (f == null) return null;
    return Attachment(name: f.name, mime: _mimeOf(f.name), bytes: await f.readAsBytes());
  }

  static String _mimeOf(String name) => switch (name.split('.').last.toLowerCase()) {
    'pdf' => 'application/pdf',
    'jpg' || 'jpeg' => 'image/jpeg',
    'png' => 'image/png',
    'webp' => 'image/webp',
    'heic' => 'image/heic',
    'txt' || 'md' || 'csv' => 'text/plain',
    'json' => 'application/json',
    'mp3' => 'audio/mpeg',
    'm4a' => 'audio/mp4',
    'wav' => 'audio/wav',
    'ogg' => 'audio/ogg',
    _ => 'application/octet-stream',
  };

  /// How far the tray's bottom slides under the pill.
  static const _tuck = 24.0;

  /// What used to grow the pill (command suggestions, the picked command, the attachment) in a narrower card stacked
  /// above it: inset on both sides, one tone below the composer, its bottom tucked under the pill's top edge.
  Widget _tray(BuildContext context, Attachment? a) {
    final t = Theme.of(context);
    final suggest = _suggestions.isNotEmpty;
    return SizedBox(
      width: double.infinity,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        // a Material, not a coloured box: the suggestions' ink shows on it
        child: Material(
          color: t.colorScheme.surfaceContainer,
          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.only(bottom: _tuck),
            child: suggest
                ? ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 280),
                    child: ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.only(top: 6),
                      children: [
                        for (final c in _suggestions)
                          InkWell(
                            onTap: () => _pickCommand(c),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                              child: Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(
                                      text: '/${c.name}',
                                      style: t.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                                    ),
                                    const TextSpan(text: '   '),
                                    TextSpan(
                                      text: c.hint(context.l10n),
                                      style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                                    ),
                                  ],
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                      ],
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (a != null)
                          a.isImage
                              ? Stack(
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(12),
                                      child: Image.memory(a.bytes, height: 72, width: 72, fit: BoxFit.cover, cacheHeight: 216),
                                    ),
                                    Positioned(
                                      top: 4,
                                      right: 4,
                                      child: Tooltip(
                                        message: context.l10n.chatRemoveAttachment,
                                        child: Material(
                                          color: t.colorScheme.scrim.withValues(alpha: 0.6),
                                          shape: const CircleBorder(),
                                          clipBehavior: Clip.antiAlias,
                                          child: InkWell(
                                            onTap: () => setState(() => _attached = null),
                                            child: Padding(
                                              padding: const EdgeInsets.all(3),
                                              child: Icon(TablerIcons.x, size: 12, color: Colors.white, semanticLabel: context.l10n.chatRemoveAttachment),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                )
                              : _FileChip(a, onRemove: () => setState(() => _attached = null)),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final a = _attached;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _chatColumnMaxWidth),
            child: BlocSelector<ChatCubit, ChatState, ({bool voice, bool writing})>(
              selector: (s) => (voice: s.voice, writing: s.writing),
              builder: (context, mode) {
                final voice = mode.voice;
                final writing = mode.writing;
                if (_wasVoice && !voice) _fieldKey = GlobalKey();
                _wasVoice = voice;
                final wide = _wide && !voice;
                // slides in from where it was: beside the + button (row) or at the composer's left edge (above)
                Widget field(double from) => TweenAnimationBuilder<double>(
                  tween: Tween(begin: from, end: 0),
                  duration: const Duration(milliseconds: 280),
                  curve: Curves.easeOutCubic,
                  builder: (_, dx, child) => Transform.translate(offset: Offset(dx, 0), child: child),
                  child: Focus(
                    key: _fieldKey,
                    canRequestFocus: false,
                    onKeyEvent: _keys,
                    child: TextField(
                      controller: _text,
                      minLines: 1,
                      maxLines: 5,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      // one line is exactly the buttons' 48 dp, so the bar is a 56 dp pill (radius = half)
                      style: t.textTheme.bodyLarge,
                      decoration: bareField(isDense: true, contentPadding: const EdgeInsets.symmetric(vertical: 12)),
                    ),
                  ),
                );
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _ListeningIndicator(voice: voice, writing: writing),
                    // painted [_tuck] lower (outside the reveal, which clips) so the pill drawn after it covers its bottom
                    Transform.translate(
                      offset: const Offset(0, _tuck),
                      child: _SmoothReveal(shown: !voice && (_suggestions.isNotEmpty || a != null), axisAlignment: 1.0, child: _tray(context, a)),
                    ),
                    Container(
                      padding: const EdgeInsets.all(4), // the send button sits 8 dp from the edge on every side
                      decoration: BoxDecoration(color: t.colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(28)), // the cards' colour
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AnimatedSize(
                            duration: const Duration(milliseconds: 280),
                            curve: Curves.easeOutCubic,
                            alignment: Alignment.topCenter,
                            child: wide
                                ? Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: field(36))
                                : const SizedBox(width: double.infinity),
                          ),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              AnimatedSwitcher(
                                duration: const Duration(milliseconds: 280),
                                switchInCurve: Curves.easeOutCubic,
                                switchOutCurve: Curves.easeInCubic,
                                transitionBuilder: (child, anim) => FadeTransition(
                                  opacity: anim,
                                  child: ScaleTransition(scale: Tween(begin: 0.72, end: 1.0).animate(anim), child: child),
                                ),
                                child: voice
                                    ? const SizedBox.square(key: ValueKey('voice-orb'), dimension: 48, child: LiveOrb())
                                    : isWeb
                                    // a file cannot be uploaded from a page yet: no paperclip to offer
                                    ? const SizedBox.square(dimension: 8)
                                    : IconButton(
                                        key: const ValueKey('attach'),
                                        tooltip: context.l10n.chatAttach,
                                        icon: const Icon(TablerIcons.plus),
                                        onPressed: _pick,
                                      ),
                              ),
                              Expanded(
                                child: LayoutBuilder(
                                  builder: (context, box) {
                                    if (box.maxWidth != _slotWidth) {
                                      _slotWidth = box.maxWidth;
                                      WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _fit() : null);
                                    }
                                    return AnimatedSize(
                                      duration: const Duration(milliseconds: 280),
                                      curve: Curves.easeOutCubic,
                                      alignment: Alignment.centerLeft,
                                      child: AnimatedSwitcher(
                                        duration: const Duration(milliseconds: 280),
                                        switchInCurve: Curves.easeOutCubic,
                                        switchOutCurve: Curves.easeInCubic,
                                        layoutBuilder: (cur, prev) => Stack(alignment: Alignment.centerLeft, children: [...prev, ?cur]),
                                        transitionBuilder: (child, anim) => FadeTransition(
                                          opacity: anim,
                                          child: ScaleTransition(scale: Tween(begin: 0.96, end: 1.0).animate(anim), child: child),
                                        ),
                                        child: voice
                                            ? Padding(
                                                key: const ValueKey('waveform'),
                                                padding: const EdgeInsets.symmetric(horizontal: 6),
                                                child: MicWaveform(level: context.read<EngineCubit>().engine.liveMicLevel, height: 48),
                                              )
                                            : KeyedSubtree(
                                                key: const ValueKey('input'),
                                                // the field is above the buttons: the row keeps its height
                                                child: wide ? const SizedBox(height: 48) : field(_leftWide ? -36 : 0),
                                              ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                              _VoiceRightActions(
                                voice: voice,
                                writing: writing,
                                onStartVoice: _startVoice,
                                onStopVoice: _stopVoice,
                                onStopReply: context.read<ChatCubit>().stop,
                                onSend: _send,
                                onLiveCamera: hasLiveCamera ? () => _openLiveCamera(voice) : null,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Sora is AI and can make mistakes',
                      textAlign: TextAlign.center,
                      style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Animates the mic button gliding into the send slot while the action button morphs smoothly into red stop.
class _VoiceRightActions extends StatefulWidget {
  const _VoiceRightActions({
    required this.voice,
    required this.writing,
    required this.onStartVoice,
    required this.onStopVoice,
    required this.onStopReply,
    required this.onSend,
    this.onLiveCamera,
  });

  final bool voice;
  final bool writing;
  final VoidCallback onStartVoice;
  final VoidCallback onStopVoice;
  final VoidCallback onStopReply;
  final VoidCallback onSend;
  final VoidCallback? onLiveCamera;

  @override
  State<_VoiceRightActions> createState() => _VoiceRightActionsState();
}

class _VoiceRightActionsState extends State<_VoiceRightActions> with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  late final CurvedAnimation _curve;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 280), value: widget.voice ? 1.0 : 0.0);
    _curve = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
  }

  @override
  void didUpdateWidget(_VoiceRightActions old) {
    super.didUpdateWidget(old);
    if (widget.voice != old.voice) {
      widget.voice ? _c.forward() : _c.reverse();
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final startBg = strongAction.backgroundColor?.resolve({});
    final endBg = stopAction.backgroundColor?.resolve({});
    return AnimatedBuilder(
      animation: _curve,
      builder: (context, _) {
        final t = _curve.value;
        final bg = Color.lerp(startBg, endBg, t);
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.onLiveCamera != null)
              IconButton(
                tooltip: context.l10n.chatLiveCamera,
                icon: const Icon(TablerIcons.camera),
                onPressed: widget.onLiveCamera,
              ),
            if (!_c.isCompleted)
              ClipRect(
                child: Align(
                  alignment: Alignment.centerRight,
                  widthFactor: (1 - t).clamp(0.0, 1.0),
                  child: Opacity(
                    opacity: (1 - t).clamp(0.0, 1.0),
                    child: Transform.translate(
                      offset: Offset(t * 28, 0),
                      child: IgnorePointer(
                        ignoring: widget.voice,
                        child: IconButton(tooltip: context.l10n.chatVoiceMode, icon: const Icon(TablerIcons.microphone), onPressed: widget.onStartVoice),
                      ),
                    ),
                  ),
                ),
              ),
            IconButton.filled(
              style: IconButton.styleFrom(backgroundColor: bg, foregroundColor: Colors.white),
              tooltip: widget.voice
                  ? context.l10n.chatStopVoice
                  : widget.writing
                  ? context.l10n.chatStop
                  : context.l10n.chatSend,
              onPressed: widget.voice
                  ? widget.onStopVoice
                  : widget.writing
                  ? widget.onStopReply
                  : widget.onSend,
              icon: AnimatedSwitcher(
                duration: const Duration(milliseconds: 260),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: ScaleTransition(scale: Tween(begin: 0.55, end: 1.0).animate(anim), child: child),
                ),
                child: Icon(
                  widget.voice || widget.writing ? TablerIcons.playerStopFilled : TablerIcons.arrowUp,
                  key: ValueKey(
                    widget.voice
                        ? 'voice-stop'
                        : widget.writing
                        ? 'reply-stop'
                        : 'send',
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Indicator above the voice-mode composer while Sora is actively listening.
class _ListeningIndicator extends StatelessWidget {
  const _ListeningIndicator({required this.voice, required this.writing});
  final bool voice;
  final bool writing;

  @override
  Widget build(BuildContext context) {
    final listening = voice && !writing ? context.select<EngineCubit, bool>((c) => c.state.view?.listen != 'busy' && !c.state.speaking) : false;
    return _SmoothReveal(
      shown: voice && !writing && listening,
      slideBegin: const Offset(0, 0.25),
      centered: true,
      child: voice
          ? Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox.square(dimension: 32, child: LiveOrb()),
                  const SizedBox(width: 4),
                  Shimmer(child: Text(context.l10n.chatListening, style: Theme.of(context).textTheme.bodyMedium)),
                ],
              ),
            )
          : null,
    );
  }
}

/// A user turn's bubble: a plan answer reads as "Konfirmasi" / "Batal", never the marker core appended results to.
String _bubbleText(BuildContext context, String text) {
  if (!text.startsWith('[[plan:')) return text;
  final end = text.indexOf(']]');
  return end > 0 && text.substring(0, end + 2).endsWith(':no]]') ? context.l10n.planCancel : context.l10n.planConfirm;
}

/// Opens a file from its card: beside the chat on a wide window, its own page on a phone.
void _openFile(BuildContext context, ViewerFile file) {
  if (WindowSize.of(context) == WindowSize.expanded) {
    context.read<ViewerCubit>().open(file);
  } else {
    GoRouter.maybeOf(context)?.push('/file', extra: file);
  }
}

/// The integration id of an `activity.integration.<id>.<phase>` code, else null.
String? _integrationOf(String activity) {
  const prefix = 'activity.integration.';
  if (!activity.startsWith(prefix)) return null;
  final id = activity.substring(prefix.length).split('.').first;
  return const {'calendar', 'sheets', 'docs', 'drive', 'gmail', 'forms', 'slides'}.contains(id) ? id : null;
}
