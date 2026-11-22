// flutter_quill's button styles are package:flutter's (deprecated) Material types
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
import 'widgets/note_selection_menu.dart';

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
    child: _Editor(id: args.id),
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
                          contextMenuBuilder: noteSelectionMenu,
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
                  config: QuillSimpleToolbarConfig(
                    // an active format (bold on, a list…) shows as a primary-coloured icon, not a filled button; the others are
                    // dimmed, since primary and their usual grey are about as light
                    buttonOptions: QuillSimpleToolbarButtonOptions(
                      // the heading picker's label as the app's button labels, in the available icons' colour (quill's own is a
                      // 13 px body style)
                      selectHeaderStyleDropdownButton: QuillToolbarSelectHeaderStyleDropdownButtonOptions(
                        textStyle: Theme.of(context).textTheme.labelLarge
                            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.6)),
                      ),
                      base: QuillToolbarBaseButtonOptions(
                        iconTheme: QuillIconTheme(
                          iconButtonUnselectedData: IconButtonData(
                            // 100% active, 60% available, 20% unavailable (undo with nothing to undo)
                            style: fm.IconButton.styleFrom(
                              foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
                              disabledForegroundColor: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.2),
                            ),
                          ),
                          iconButtonSelectedData: IconButtonData(
                            style: fm.IconButton.styleFrom(
                              backgroundColor: Colors.transparent,
                              foregroundColor: Theme.of(context).colorScheme.primary,
                            ),
                          ),
                        ),
                      ),
                    ),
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
