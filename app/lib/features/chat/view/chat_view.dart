// The chat on Sora's home: the conversation (newest at the bottom, lazy) and the composer. Only this listens to the
// chat cubit; a streaming reply rebuilds the list's visible rows, never the home page around it.
import 'dart:io';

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
import '../../../ui/voice/voice_ring.dart';
import '../../assistant/bloc/engine_cubit.dart';
import '../bloc/chat_cubit.dart';
import '../data/chat_bridge.dart';
import 'reply_text.dart';
import 'slash_commands.dart';

class ChatView extends StatefulWidget {
  const ChatView({super.key, this.empty, required this.barSlot, required this.flying});

  /// Shown below the orb while the conversation has no messages (a greeting, or why Sora is not ready).
  final Widget? empty;

  /// Where the orb sits in the app bar once the chat has messages; `flying` is true while it travels there or back
  /// (the app bar hides its own orb meanwhile).
  final GlobalKey barSlot;
  final ValueNotifier<bool> flying;

  @override
  State<ChatView> createState() => _ChatViewState();
}

/// The orb waits above the greeting in an empty chat and flies up to the app bar with the first message (and back
/// down for a new conversation).
class _ChatViewState extends State<ChatView> with SingleTickerProviderStateMixin {
  final _stack = GlobalKey();
  final _emptySlot = GlobalKey();
  late final _fly = AnimationController(vsync: this, duration: const Duration(milliseconds: 560))
    ..addStatusListener((st) {
      if (st == AnimationStatus.completed) {
        widget.flying.value = false;
        setState(() => _flight = null);
      }
    });

  /// Whether the orb was last in the empty chat (null = not drawn yet), and the flight in progress (global rects).
  bool? _wasEmpty;
  (Rect, Rect)? _flight;

  @override
  void dispose() {
    _fly.dispose();
    super.dispose();
  }

  static Rect? _rectOf(GlobalKey k) {
    final box = k.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// When the chat turns empty or not: fly the orb between the greeting and the app bar.
  void _track(bool empty) {
    if (_wasEmpty == empty) return;
    final was = _wasEmpty;
    // where it is now, measured before this frame replaces the empty chat
    final from = was == null ? null : _rectOf(was ? _emptySlot : widget.barSlot);
    _wasEmpty = empty;
    if (from == null) return;
    widget.flying.value = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final to = _rectOf(empty ? _emptySlot : widget.barSlot);
      if (!mounted || to == null) {
        widget.flying.value = false;
        return;
      }
      setState(() => _flight = (from, to));
      _fly.forward(from: 0);
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: IgnoreKeyboard(
          child: Stack(
            key: _stack,
            // the orb flies over the app bar too
            clipBehavior: Clip.none,
            children: [
              BlocBuilder<ChatCubit, ChatState>(
                buildWhen: (a, b) => a.messages != b.messages,
                builder: (context, s) {
                  final m = s.messages;
                  _track(m.isEmpty);
                  if (m.isEmpty) {
                    return Center(
                      // scrolls when the keyboard and the command list leave little room
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ValueListenableBuilder(
                              valueListenable: widget.flying,
                              builder: (context, flying, child) => Opacity(opacity: flying ? 0 : 1, child: child),
                              child: SizedBox.square(key: _emptySlot, dimension: 120, child: const LiveOrb()),
                            ),
                            if (widget.empty != null) widget.empty!,
                          ],
                        ),
                      ),
                    );
                  }
                  return ListView.builder(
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
              if (_flight != null)
                AnimatedBuilder(
                  animation: _fly,
                  builder: (context, _) {
                    final box = _stack.currentContext?.findRenderObject() as RenderBox?;
                    final origin = box?.localToGlobal(Offset.zero) ?? Offset.zero;
                    final t = Curves.easeInOutCubic.transform(_fly.value);
                    final r = Rect.lerp(_flight!.$1, _flight!.$2, t)!.shift(-origin);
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
            child: Container(
              padding: const EdgeInsets.fromLTRB(4, 4, 6, 4),
              decoration: BoxDecoration(
                color: t.colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(28),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_suggestions.isNotEmpty)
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
                  if (_command case final c?)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 8, 0),
                      child: InputChip(
                        avatar: Icon(c.icon, size: 16),
                        label: Text('/${c.name}'),
                        onDeleted: () => setState(() => _command = null),
                      ),
                    ),
                  if (a != null)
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
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      IconButton(tooltip: 'Lampirkan', icon: const Icon(TablerIcons.plus), onPressed: _pick),
                      Expanded(
                        child: TextField(
                          controller: _text,
                          minLines: 1,
                          maxLines: 5,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _send(),
                          decoration: InputDecoration(
                            hintText: _command == null ? 'Tanya Sora, atau ketik / untuk perintah' : _command!.line,
                            border: InputBorder.none,
                          ),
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
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
