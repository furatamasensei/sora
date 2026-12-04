import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/widgets/dialogs.dart';
import '../../../l10n/l10n.dart';
import '../../../core/widgets/readable.dart';
import '../bloc/notes_cubit.dart';
import '../data/memo.dart';
import '../data/note_markdown.dart';
import '../data/notes_repository.dart';
import 'widgets/folder_picker.dart';
import 'widgets/note_image.dart';
import 'widgets/note_selection_menu.dart';
import 'widgets/note_toolbar.dart';
import 'package:sora/core/widgets/edge_fade.dart';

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

  /// Its folder; a new note goes in the folder being viewed.
  late String? _folder = _old?.inFolder ?? _cubit.state.folder;
  bool _deleted = false;

  /// The format bar comes a frame after the note: the page's first frame (before its open transition starts) is
  /// lighter, so the note opens sooner.
  bool _toolbar = false;

  @override
  void initState() {
    super.initState();
    _uploads; // listen from the start
    WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? setState(() => _toolbar = true) : null);
  }

  @override
  void dispose() {
    _uploads.cancel();
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _leave() async {
    if (!_deleted) {
      final body = deltaToMarkdown(_body.document.toDelta());
      _added.difference(noteImages(body).toSet()).forEach(_repo.discard); // put in, then taken out again
      final memo = (_old ?? const Memo()).copyWith(title: _title.text.trim(), body: body, pinned: _pinned, inFolder: () => _folder);
      await _cubit.save(widget.id, memo);
    }
    if (mounted) context.pop();
  }

  static const _maxBytes = 10 * 1024 * 1024;

  /// The system's image picker, then the image on its own line at the cursor at once; it uploads behind the scenes
  /// and [_uploads] swaps in its stored src.
  Future<void> _addImage() async {
    final picked = await FilePicker.pickFiles(type: FileType.image);
    if (!mounted || picked.isEmpty) return;
    final f = picked.first;
    if (!NotesRepository.imageMimes.containsKey(f.extension?.toLowerCase())) return toast(context, context.l10n.notesImageUnsupported);
    final size = await f.length();
    if (!mounted) return;
    if (size == null || size > _maxBytes) return toast(context, context.l10n.notesImageTooLarge);
    final bytes = await f.readAsBytes();
    if (!mounted) return;
    final src = _repo.addImage(f.name, bytes);
    _added.add(src);
    final sel = _body.selection;
    final at = sel.isValid ? sel.start : _body.document.length - 1;
    _body.replaceText(at, sel.isValid ? sel.end - sel.start : 0, BlockEmbed.image(src), TextSelection.collapsed(offset: at + 1));
  }

  late final NotesRepository _repo = context.read<NotesRepository>();

  /// Images put in while this page is open (their stored src once uploaded), for those taken out before saving.
  final _added = <String>{};

  /// An upload done while the note is open: its stored src replaces the placeholder in the editor.
  late final StreamSubscription<(String, String)> _uploads = _repo.uploaded.listen((u) {
    if (_added.remove(u.$1)) _added.add(u.$2);
    final off = imageOffset(_body.document.toDelta(), u.$1);
    if (off != null) _body.replaceText(off, 1, BlockEmbed.image(u.$2), null);
  });

  Future<void> _delete() async {
    final ok = await confirm(
      context,
      title: context.l10n.notesDeleteNoteTitle,
      body: context.l10n.notesDeleteNoteBody,
      action: context.l10n.notesDelete,
    );
    if (!ok) return;
    _deleted = true;
    _added.forEach(_repo.discard); // the saved ones go with the note
    await _cubit.delete(widget.id);
    if (mounted) context.pop();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) => didPop ? null : _leave(),
    child: Scaffold(
      appBar: FadeAppBar(
        actions: [
          IconButton(
            tooltip: _pinned ? context.l10n.notesUnpin : context.l10n.notesPin,
            icon: Icon(_pinned ? TablerIcons.pinFilled : TablerIcons.pin),
            onPressed: () => setState(() => _pinned = !_pinned),
          ),
          IconButton(
            tooltip: context.l10n.notesMoveToFolder,
            icon: const Icon(TablerIcons.folder),
            onPressed: () async {
              final to = await pickFolder(context, _cubit.state, current: _folder);
              if (to != null && mounted) setState(() => _folder = to.$1);
            },
          ),
          if (_old != null)
            IconButton(tooltip: context.l10n.notesDeleteNote, icon: const Icon(TablerIcons.trash), onPressed: _delete),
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
                      decoration: InputDecoration(hintText: context.l10n.notesEditorTitle, border: InputBorder.none, filled: false),
                    ),
                    Expanded(
                      child: QuillEditor.basic(
                        controller: _body,
                        config: QuillEditorConfig(
                          placeholder: context.l10n.notesEditorBody,
                          contextMenuBuilder: noteSelectionMenu,
                          embedBuilders: const [NoteImageEmbed()],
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
          // the bar's height and colour until it is built, so nothing moves
          _toolbar
              ? NoteToolbar(controller: _body, onImage: _addImage)
              : ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerLow, child: const SizedBox(height: 48)),
        ],
      ),
    ),
  );
}
