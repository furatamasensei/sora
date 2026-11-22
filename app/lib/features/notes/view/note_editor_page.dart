// flutter_quill still uses package:flutter's (deprecated) Material; its Theme has to come from there
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as fm;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/readable.dart';
import '../bloc/notes_cubit.dart';
import '../data/memo.dart';
import '../data/note_markdown.dart';

/// What the notes page hands the editor.
typedef NoteEditorArgs = ({NotesCubit cubit, String id});

/// Writes one note, formatted as you type (markdown marks like `# `, `- `, `**…**` turn into the format; the toolbar
/// too). Saved as markdown when leaving the page (an empty new note is dropped).
class NoteEditorPage extends StatelessWidget {
  const NoteEditorPage({super.key, required this.args});
  final NoteEditorArgs args;

  @override
  Widget build(BuildContext context) => BlocProvider.value(
    value: args.cubit,
    // the editor's toolbar and dialogs need their texts; only this page uses them
    // flutter_quill is built on package:flutter's Material, which the app (on material_ui) does not provide: without
    // this it falls back to the light theme (its disabled undo/redo were dark on dark, i.e. invisible)
    child: fm.Theme(
      data: _flutterTheme(Theme.of(context)),
      child: Localizations.override(
        context: context,
        delegates: const [FlutterQuillLocalizations.delegate],
        child: _Editor(id: args.id),
      ),
    ),
  );
}

/// The app's theme in package:flutter's Material types, for flutter_quill.
fm.ThemeData _flutterTheme(ThemeData t) {
  final c = t.colorScheme;
  return fm.ThemeData(
    fontFamily: 'Inter',
    colorScheme: fm.ColorScheme(
      brightness: c.brightness,
      primary: c.primary,
      onPrimary: c.onPrimary,
      primaryContainer: c.primaryContainer,
      onPrimaryContainer: c.onPrimaryContainer,
      secondary: c.secondary,
      onSecondary: c.onSecondary,
      secondaryContainer: c.secondaryContainer,
      onSecondaryContainer: c.onSecondaryContainer,
      tertiary: c.tertiary,
      onTertiary: c.onTertiary,
      error: c.error,
      onError: c.onError,
      surface: c.surface,
      onSurface: c.onSurface,
      onSurfaceVariant: c.onSurfaceVariant,
      surfaceContainerLowest: c.surfaceContainerLowest,
      surfaceContainerLow: c.surfaceContainerLow,
      surfaceContainer: c.surfaceContainer,
      surfaceContainerHigh: c.surfaceContainerHigh,
      surfaceContainerHighest: c.surfaceContainerHighest,
      outline: c.outline,
      outlineVariant: c.outlineVariant,
      inverseSurface: c.inverseSurface,
      onInverseSurface: c.onInverseSurface,
      inversePrimary: c.inversePrimary,
      shadow: c.shadow,
      scrim: c.scrim,
      surfaceTint: c.surfaceTint,
    ),
  );
}

class _Editor extends StatefulWidget {
  const _Editor({required this.id});
  final String id;

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final NotesCubit _cubit = context.read<NotesCubit>();
  late final Memo? _old = _cubit.state.memos[widget.id];
  late final _title = TextEditingController(text: _old?.title ?? '');
  late final _body = QuillController(
    document: Document.fromDelta(markdownToDelta(_old?.body ?? '')),
    selection: const TextSelection.collapsed(offset: 0),
  );
  late bool _pinned = _old?.pinned ?? false;
  bool _deleted = false;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _leave() async {
    if (!_deleted) {
      await _cubit.save(widget.id, Memo(title: _title.text.trim(), body: deltaToMarkdown(_body.document.toDelta()), pinned: _pinned));
    }
    if (mounted) context.pop();
  }

  Future<void> _delete() async {
    if (!await confirm(context, title: 'Hapus catatan ini?', body: 'Terhapus di semua perangkat.')) return;
    _deleted = true;
    await _cubit.delete(widget.id);
    if (mounted) context.pop();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) => didPop ? null : _leave(),
    child: Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            tooltip: _pinned ? 'Lepas sematan' : 'Sematkan',
            icon: Icon(_pinned ? TablerIcons.pinFilled : TablerIcons.pin),
            onPressed: () => setState(() => _pinned = !_pinned),
          ),
          if (_old != null) IconButton(tooltip: 'Hapus catatan', icon: const Icon(TablerIcons.trash), onPressed: _delete),
        ],
      ),
      body: Column(
        // the toolbar's colour spans the screen
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Readable(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  children: [
                    TextField(
                      controller: _title,
                      style: Theme.of(context).textTheme.titleLarge,
                      decoration: const InputDecoration(hintText: 'Judul', border: InputBorder.none),
                    ),
                    Expanded(
                      child: QuillEditor.basic(
                        controller: _body,
                        config: QuillEditorConfig(
                          placeholder: 'Tulis catatan…',
                          autoFocus: _old == null,
                          expands: true,
                          padding: const EdgeInsets.only(top: 8, bottom: 16),
                          // markdown marks as you type; flutter_quill flags these experimental
                          // ignore: experimental_member_use
                          characterShortcutEvents: standardCharactersShortcutEvents,
                          // ignore: experimental_member_use
                          spaceShortcutEvents: standardSpaceShorcutEvents,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // full width, under the page's readable column, in the to-do cards' colour (a Material 3 card's default).
          // Only what markdown can keep, in one row that scrolls sideways; its edges fade so the cut-off buttons show
          // there is more. (The toolbar's own scrolling row squeezes its arrow hints; its Wrap given unbounded width is
          // one plain row.)
          ColoredBox(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (r) => const LinearGradient(
                colors: [Colors.transparent, Colors.black, Colors.black, Colors.transparent],
                stops: [0, 0.06, 0.94, 1],
              ).createShader(r),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: QuillSimpleToolbar(
                  controller: _body,
                  config: const QuillSimpleToolbarConfig(
                    multiRowsDisplay: true,
                    showFontFamily: false,
                    showFontSize: false,
                    showUnderLineButton: false,
                    showColorButton: false,
                    showBackgroundColorButton: false,
                    showClearFormat: false,
                    showCodeBlock: false,
                    showIndent: false,
                    showSearchButton: false,
                    showSubscript: false,
                    showSuperscript: false,
                    showDividers: false,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
