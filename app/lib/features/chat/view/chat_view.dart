// The chat on Sora's home: the conversation (newest at the bottom, lazy) and the composer. Only this listens to the
// chat cubit; a streaming reply rebuilds the list's visible rows, never the home page around it.
import 'dart:io';
import 'dart:math' show max;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/theme.dart';
import '../../../core/config.dart';
import '../../../core/widgets/keyboard_inset.dart';
import '../../../core/widgets/shimmer.dart';
import '../../../ui/voice/mic_waveform.dart';
import '../../../ui/voice/voice_ring.dart';
import '../../assistant/bloc/engine_cubit.dart';
import '../bloc/chat_cubit.dart';
import '../data/chat_bridge.dart';
import 'reply_text.dart';
import 'slash_commands.dart';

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

  @override
  void initState() {
    super.initState();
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
          child: IconButton.filledTonal(
            tooltip: 'Ke pesan terbaru',
            onPressed: _toBottom,
            icon: const Icon(TablerIcons.arrowDown, size: 20),
          ),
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

  @override
  void dispose() {
    _scroll.dispose();
    _away.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: IgnoreKeyboard(
          child: Stack(
            children: [
              BlocConsumer<ChatCubit, ChatState>(
                // another conversation opens at its newest message, without the button left from the last one
                // another conversation, or the user's own new message: at the newest message, no button
                listenWhen: (a, b) =>
                    a.session != b.session ||
                    (b.messages.length > a.messages.length && b.messages.isNotEmpty && b.messages.last.fromUser),
                listener: (context, s) {
                  if (_scroll.hasClients) _scroll.jumpTo(0);
                  _away.value = false;
                },
                buildWhen: (a, b) => a.messages != b.messages,
                builder: (context, s) {
                  final m = s.messages;
                  if (m.isEmpty) {
                    return Center(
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
                    );
                  }
                  return ListView.builder(
                    controller: _scroll,
                    // newest at the bottom and kept in view while it grows, unless the user scrolled up
                    reverse: true,
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    itemCount: m.length,
                    itemBuilder: (context, i) {
                      final at = m.length - 1 - i;
                      final msg = m[at];
                      return _Row(
                        key: ValueKey('${msg.fromUser}-${msg.id}-$at'),
                        message: msg,
                        question: msg.fromUser ? null : _questionBefore(m, at),
                      );
                    },
                  );
                },
              ),
              // content fades out under the app bar and above the composer (painted over a solid page: no layer)
              const _Fade(top: true),
              const _Fade(top: false),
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
}

/// A strip at the top or bottom edge of the conversation that fades the content into the page colour.
class _Fade extends StatelessWidget {
  const _Fade({required this.top});
  final bool top;

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    return Positioned(
      left: 0,
      right: 0,
      top: top ? 0 : null,
      bottom: top ? null : 0,
      height: 24,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: top ? Alignment.topCenter : Alignment.bottomCenter,
              end: top ? Alignment.bottomCenter : Alignment.topCenter,
              colors: [bg, bg.withValues(alpha: 0)],
            ),
          ),
        ),
      ),
    );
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
  const _Row({super.key, required this.message, this.question});
  final ChatMessage message;
  final String? question;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final m = message;
    final wide = MediaQuery.sizeOf(context).width >= wideLayout;
    final maxW = wide ? 640.0 : MediaQuery.sizeOf(context).width * 0.82;
    if (m.fromUser) {
      final a = m.attachment;
      return Align(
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
                ),
              Container(
                margin: const EdgeInsets.only(top: 20, bottom: 4),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: t.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: SelectableText(
                  m.text,
                  style: t.textTheme.bodyLarge?.copyWith(color: t.colorScheme.onPrimaryContainer),
                ),
              ),
            ],
          ),
        ),
      );
    }
    final waiting = m.status == ReplyStatus.writing && m.text.isEmpty;
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: wide ? 720 : double.infinity),
        child: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (waiting)
                Shimmer(child: Text(m.activity.isEmpty ? 'Berpikir…' : m.activity, style: t.textTheme.bodyLarge))
              else if (m.status == ReplyStatus.failed)
                Text(m.text, style: t.textTheme.bodyLarge?.copyWith(color: t.colorScheme.error))
              else
                ReplyText(
                  m.text,
                  style: t.textTheme.bodyLarge,
                  // the UI block's taps: a message to Sora, or a link in the browser
                  onAction: (kind, value) => kind == 'url'
                      ? launchUrl(Uri.parse(value), mode: LaunchMode.externalApplication)
                      : context.read<ChatCubit>().send(value),
                ),
              if (m.status == ReplyStatus.stopped)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('Dihentikan', style: t.textTheme.labelSmall?.copyWith(color: t.colorScheme.outline)),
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
      ),
    );
  }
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

/// Copy, rate and read aloud under a finished reply.
class _Actions extends StatelessWidget {
  const _Actions({required this.message});
  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme.onSurfaceVariant;
    return Transform.translate(
      offset: const Offset(-8, 0),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Salin',
            visualDensity: VisualDensity.compact,
            icon: Icon(TablerIcons.copy, size: 18, color: c),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: splitUi(message.text).$1)); // the words, not the UI markup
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

  /// The slash command picked for this message (shown as a chip at the left of the field).
  SlashCommand? _command;

  /// The commands for what is typed after "/" (none once a command is picked or a space typed).
  List<SlashCommand> get _suggestions {
    final t = _text.text;
    if (_command != null || !t.startsWith('/') || t.contains(' ')) return const [];
    return matchingCommands(t.substring(1), phone: Platform.isAndroid);
  }

  @override
  void initState() {
    super.initState();
    _text.addListener(_typed);
  }

  String _lastText = '';

  /// Only the "/" list depends on the typing: rebuild when it may change.
  void _typed() {
    final t = _text.text;
    if ((t.startsWith('/') || _lastText.startsWith('/')) && t != _lastText) setState(() {});
    _lastText = t;
  }

  void _pickCommand(SlashCommand c) {
    if (c.app) {
      context.read<ChatCubit>().newChat(); // `/baru`: the app's own, nothing sent to Sora
      _text.clear();
      return;
    }
    setState(() => _command = c);
    _text.clear();
  }

  /// The largest file sent to Sora (the model reads it whole).
  static const _maxBytes = 15 * 1024 * 1024;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _send() {
    final cubit = context.read<ChatCubit>();
    if ((_text.text.trim().isEmpty && _attached == null) || cubit.state.writing) return;
    final c = _command;
    cubit.send(c == null ? _text.text : '/${c.name} ${_text.text.trim()}', attachment: _attached);
    _text.clear();
    setState(() {
      _attached = null;
      _command = null;
    });
  }

  void _startVoice() {
    FocusManager.instance.primaryFocus?.unfocus();
    context.read<ChatCubit>().setVoice(true);
  }

  void _stopVoice() {
    final cubit = context.read<ChatCubit>();
    cubit.stop();
    cubit.setVoice(false);
  }

  Future<void> _pick() async {
    final source = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(TablerIcons.photo),
              title: const Text('Foto dari galeri'),
              onTap: () => Navigator.pop(context, 'gallery'),
            ),
            // a computer has no camera picker
            if (Platform.isAndroid)
              ListTile(
                leading: const Icon(TablerIcons.camera),
                title: const Text('Ambil foto'),
                onTap: () => Navigator.pop(context, 'camera'),
              ),
            ListTile(
              leading: const Icon(TablerIcons.file),
              title: const Text('File atau PDF'),
              onTap: () => Navigator.pop(context, 'file'),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    final a = await (source == 'file'
        ? _file()
        : _photo(source == 'camera' ? ImageSource.camera : ImageSource.gallery));
    if (!mounted || a == null) return;
    if (a.bytes.length > _maxBytes) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('File terlalu besar (maks. 15 MB)')));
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

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final a = _attached;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: BlocSelector<ChatCubit, ChatState, ({bool voice, bool writing})>(
              selector: (s) => (voice: s.voice, writing: s.writing),
              builder: (context, mode) {
                final voice = mode.voice;
                final writing = mode.writing;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (voice) _ListeningIndicator(writing: writing),
                    Container(
                      padding: const EdgeInsets.all(4), // the send button sits 8 dp from the edge on every side
                      decoration: BoxDecoration(
                        color: t.colorScheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(28),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (!voice && _suggestions.isNotEmpty)
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxHeight: 280),
                              child: ListView(
                                shrinkWrap: true,
                                padding: const EdgeInsets.only(top: 6),
                                children: [
                                  for (final c in _suggestions)
                                    ListTile(
                                      dense: true,
                                      leading: Icon(c.icon, size: 20),
                                      title: Text('/${c.name}'),
                                      subtitle: Text(c.line),
                                      onTap: () => _pickCommand(c),
                                    ),
                                ],
                              ),
                            ),
                          // the picked command above the field, like an attachment (in the row it squeezed the text)
                          if (!voice && _command != null)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 8, 8, 0),
                              child: InputChip(
                                avatar: Icon(_command!.icon, size: 16),
                                label: Text('/${_command!.name}'),
                                onDeleted: () => setState(() => _command = null),
                              ),
                            ),
                          if (!voice && a != null)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 8, 8, 0),
                              child: a.isImage
                                  ? Stack(
                                      children: [
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(12),
                                          child: Image.memory(
                                            a.bytes,
                                            height: 72,
                                            width: 72,
                                            fit: BoxFit.cover,
                                            cacheHeight: 216,
                                          ),
                                        ),
                                        Positioned(
                                          top: 2,
                                          right: 2,
                                          child: IconButton.filledTonal(
                                            tooltip: 'Hapus lampiran',
                                            visualDensity: VisualDensity.compact,
                                            iconSize: 14,
                                            icon: const Icon(TablerIcons.x),
                                            onPressed: () => setState(() => _attached = null),
                                          ),
                                        ),
                                      ],
                                    )
                                  : _FileChip(a, onRemove: () => setState(() => _attached = null)),
                            ),
                          Row(
                            crossAxisAlignment: voice ? CrossAxisAlignment.center : CrossAxisAlignment.end,
                            children: [
                              AnimatedSwitcher(
                                duration: const Duration(milliseconds: 220),
                                child: voice
                                    ? const SizedBox.square(key: ValueKey('voice-orb'), dimension: 48, child: LiveOrb())
                                    : IconButton(
                                        key: const ValueKey('attach'),
                                        tooltip: 'Lampirkan',
                                        icon: const Icon(TablerIcons.plus),
                                        onPressed: _pick,
                                      ),
                              ),
                              Expanded(
                                child: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 220),
                                  child: voice
                                      ? Padding(
                                          key: const ValueKey('waveform'),
                                          padding: const EdgeInsets.symmetric(horizontal: 6),
                                          child: MicWaveform(
                                            level: context.read<EngineCubit>().engine.liveMicLevel,
                                            height: 48,
                                          ),
                                        )
                                      : TextField(
                                          key: const ValueKey('input'),
                                          controller: _text,
                                          minLines: 1,
                                          maxLines: 5,
                                          textInputAction: TextInputAction.send,
                                          onSubmitted: (_) => _send(),
                                          // one line is exactly the buttons' 48 dp, so the bar is a 56 dp pill (radius = half)
                                          style: t.textTheme.bodyLarge,
                                          decoration: const InputDecoration(
                                            border: InputBorder.none,
                                            isDense: true,
                                            contentPadding: EdgeInsets.symmetric(vertical: 12),
                                          ),
                                        ),
                                ),
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  AnimatedSize(
                                    duration: const Duration(milliseconds: 220),
                                    curve: Curves.easeOutCubic,
                                    alignment: Alignment.centerRight,
                                    child: voice
                                        ? const SizedBox.shrink()
                                        : IconButton(
                                            tooltip: 'Mode suara',
                                            icon: const Icon(TablerIcons.microphone),
                                            onPressed: _startVoice,
                                          ),
                                  ),
                                  AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 220),
                                    child: voice
                                        ? IconButton.filled(
                                            key: const ValueKey('voice-stop'),
                                            style: stopAction,
                                            tooltip: 'Hentikan mode suara',
                                            icon: const Icon(TablerIcons.playerStopFilled),
                                            onPressed: _stopVoice,
                                          )
                                        : writing
                                        ? IconButton.filled(
                                            key: const ValueKey('reply-stop'),
                                            style: strongAction,
                                            tooltip: 'Hentikan',
                                            icon: const Icon(TablerIcons.playerStopFilled),
                                            onPressed: context.read<ChatCubit>().stop,
                                          )
                                        : IconButton.filled(
                                            key: const ValueKey('send'),
                                            style: strongAction,
                                            tooltip: 'Kirim',
                                            icon: const Icon(TablerIcons.arrowUp),
                                            onPressed: _send,
                                          ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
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

/// Indicator above the voice-mode composer while Sora is actively listening.
class _ListeningIndicator extends StatelessWidget {
  const _ListeningIndicator({required this.writing});
  final bool writing;

  @override
  Widget build(BuildContext context) => BlocSelector<EngineCubit, EngineState, bool>(
    selector: (s) => s.view?.listen != 'busy' && !s.speaking,
    builder: (context, listening) {
      final shown = !writing && listening;
      return AnimatedSize(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        child: AnimatedOpacity(
          opacity: shown ? 1 : 0,
          duration: const Duration(milliseconds: 200),
          child: shown
              ? Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox.square(dimension: 32, child: LiveOrb()),
                      const SizedBox(width: 4),
                      Shimmer(
                        child: Text('Sora mendengarkan', style: Theme.of(context).textTheme.bodyMedium),
                      ),
                    ],
                  ),
                )
              : const SizedBox.shrink(),
        ),
      );
    },
  );
}
