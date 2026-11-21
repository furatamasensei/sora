import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/readable.dart';
import '../bloc/notes_cubit.dart';
import '../data/memo.dart';

/// What the notes page hands the editor.
typedef NoteEditorArgs = ({NotesCubit cubit, String id});

/// Writes one note; it is saved when leaving the page (an empty new note is dropped).
class NoteEditorPage extends StatelessWidget {
  const NoteEditorPage({super.key, required this.args});
  final NoteEditorArgs args;

  @override
  Widget build(BuildContext context) => BlocProvider.value(value: args.cubit, child: _Editor(id: args.id));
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
  late final _body = TextEditingController(text: _old?.body ?? '');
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
      await _cubit.save(widget.id, Memo(title: _title.text.trim(), body: _body.text.trimRight(), pinned: _pinned));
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
      body: Readable(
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
                child: TextField(
                  controller: _body,
                  autofocus: _old == null,
                  maxLines: null,
                  expands: true,
                  keyboardType: TextInputType.multiline,
                  textAlignVertical: TextAlignVertical.top,
                  decoration: const InputDecoration(hintText: 'Tulis catatan…', border: InputBorder.none),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
