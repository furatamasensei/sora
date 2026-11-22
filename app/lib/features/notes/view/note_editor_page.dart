import 'package:file_picker/file_picker.dart';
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
import '../data/notes_repository.dart';
import 'widgets/note_image.dart';
import 'widgets/note_selection_menu.dart';
import 'widgets/note_toolbar.dart';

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

  static const _imageMimes = {'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'png': 'image/png', 'gif': 'image/gif', 'webp': 'image/webp', 'heic': 'image/heic'};
  static const _maxBytes = 10 * 1024 * 1024;

  /// The system's image picker, then the image on its own line at the cursor at once (from the picked bytes) while it
  /// uploads; then its stored id replaces the placeholder, here and in the saved note (the page may be gone by then).
  /// A failed upload takes the image out again.
  // shortcut: an image taken out of a note stays stored on the server; delete unreferenced ids if storage matters.
  Future<void> _addImage() async {
    final picked = await FilePicker.pickFiles(type: FileType.image);
    if (!mounted || picked.isEmpty) return;
    final f = picked.first;
    final mime = _imageMimes[f.extension?.toLowerCase()];
    if (mime == null) return toast(context, 'Jenis gambar tidak didukung');
    final size = await f.length();
    if (!mounted) return;
    if (size == null || size > _maxBytes) return toast(context, 'Gambar terlalu besar (maks. 10 MB)');
    final bytes = await f.readAsBytes();
    if (!mounted) return;
    final repo = context.read<NotesRepository>();
    final local = 'local:p${DateTime.now().microsecondsSinceEpoch}';
    repo.remember(local, bytes);
    final sel = _body.selection;
    final at = sel.isValid ? sel.start : _body.document.length - 1;
    _body.replaceText(at, sel.isValid ? sel.end - sel.start : 0, BlockEmbed.image(local), TextSelection.collapsed(offset: at + 1));

    final id = await repo.uploadImage(f.name, mime, bytes);
    final done = id == null ? null : 'att:$id';
    if (done != null) repo.remember(done, bytes);
    if (mounted) {
      final off = imageOffset(_body.document.toDelta(), local);
      if (off != null) _body.replaceText(off, 1, done == null ? '' : BlockEmbed.image(done), null);
      if (done == null) toast(context, 'Gagal mengunggah ${f.name}');
    }
    // the note may already be saved with the placeholder (the page was left meanwhile; the notes page too, maybe)
    final open = !_cubit.isClosed;
    final saved = (open ? _cubit.state.memos : repo.snapshot)?[widget.id];
    if (saved == null || !saved.body.contains(local)) return;
    final fixed = saved.copyWith(body: replaceImage(saved.body, local, done));
    await (open ? _cubit.save(widget.id, fixed) : repo.save(widget.id, fixed));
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
          NoteToolbar(controller: _body, onImage: _addImage),
        ],
      ),
    ),
  );
}
