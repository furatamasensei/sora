import 'dart:typed_data';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/readable.dart';
import '../bloc/todo_list_cubit.dart';
import '../data/todo_item.dart';
import 'widgets/add_chip.dart';
import 'widgets/add_task_card.dart';
import 'widgets/attachment_grid.dart';
import 'widgets/creator_chip.dart';
import 'widgets/due_chips.dart';
import 'widgets/link_card.dart';
import 'widgets/tag_chip.dart';
import 'widgets/task_header.dart';
import 'widgets/todo_item_tile.dart';
import 'widgets/tree_branch.dart';

/// What the list card does for a task, shared with its page so both behave the same (pickers, confirms, undo).
class TodoTaskActions {
  const TodoTaskActions({
    required this.toggle,
    required this.pickDue,
    required this.pickDate,
    required this.pickTime,
    required this.preview,
    required this.clearDue,
    required this.tags,
    required this.attach,
    required this.openAttachment,
    required this.removeAttachment,
    required this.remove,
  });
  final Future<void> Function(List<String> path, TodoItem item) toggle, pickDue, pickDate, pickTime, tags, remove;

  /// An image attachment's bytes for its preview card.
  final Future<Uint8List?> Function(TodoAttachment a) preview;
  final Future<void> Function(List<String> path) clearDue, attach;
  final Future<void> Function(TodoAttachment a) openAttachment;
  final Future<void> Function(List<String> path, TodoAttachment a) removeAttachment;
}

/// What the list card hands the task page.
typedef TodoTaskArgs = ({TodoListCubit cubit, List<String> path, Map<String, String> tags, TodoTaskActions actions});

/// One task to read, Notion-like: its title, chips, attachments and subtasks; its actions sit in the app bar.
class TodoTaskPage extends StatelessWidget {
  const TodoTaskPage({super.key, required this.args});
  final TodoTaskArgs args;

  @override
  Widget build(BuildContext context) => BlocProvider.value(value: args.cubit, child: _Task(args: args));
}

class _Task extends StatefulWidget {
  const _Task({required this.args});
  final TodoTaskArgs args;

  @override
  State<_Task> createState() => _TaskState();
}

class _TaskState extends State<_Task> {
  /// Follows a rename made here.
  late List<String> _path = widget.args.path;
  bool _closing = false;

  TodoTaskActions get _actions => widget.args.actions;
  TodoListCubit get _cubit => context.read<TodoListCubit>();

  /// The task went away (deleted here, on another device or by Sora): this page has nothing left to show.
  void _close() {
    if (_closing) return;
    _closing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.pop();
    });
  }

  Future<void> _rename(TodoItem item, String t) async {
    final parent = _path.sublist(0, _path.length - 1);
    setState(() => _path = [...parent, t]); // before the cubit emits, so the page finds it under its new name
    await _cubit.renameAt([...parent, item.text], t);
  }

  Future<void> _delete(TodoItem item) async {
    final ok = await confirm(context, title: 'Hapus tugas?', body: '"${item.text}" akan dihapus.', action: 'Hapus');
    if (!ok || !mounted) return;
    _closing = true;
    await _actions.remove(_path, item);
    if (mounted) context.pop();
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<TodoListCubit, TodoListState>(
    builder: (context, s) {
      final item = itemAt(s.items, _path);
      if (item == null) {
        _close();
        return const Scaffold();
      }
      return Scaffold(
        appBar: AppBar(
          actions: [
            IconButton(tooltip: 'Hapus', icon: const Icon(TablerIcons.trash), onPressed: () => _delete(item)),
          ],
        ),
        body: Readable(child: _body(context, item)),
      );
    },
  );

  /// The subtask being edited in place (long press), by its text.
  String? _editing;

  /// A subtask row exactly like the list page's rows: on the tree line (28) with its card at 40, swipe to remove.
  Widget _subTile(TodoItem parent, TodoItem c, int index) {
    final path = [..._path, c.text];
    return TreeBranch(
      key: ValueKey('s:${c.text}'),
      first: index == 0,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(40, 4, 16, 4),
        child: Dismissible(
          key: ValueKey('d:${c.text}'),
          onDismissed: (_) => _actions.remove(path, c),
          background: Card(margin: EdgeInsets.zero, color: Theme.of(context).colorScheme.errorContainer),
          child: TodoItemTile(
            item: c,
            index: index,
            tagColors: widget.args.tags,
            editing: _editing == c.text,
            onToggle: () => _cubit.toggleAt(path),
            onTap: () => context.push('/todo/task', extra: (cubit: _cubit, path: path, tags: widget.args.tags, actions: _actions)),
            onEditMode: () => setState(() => _editing = _editing == c.text ? null : c.text),
            onRename: (t) {
              setState(() => _editing = null);
              _cubit.renameAt(path, t);
            },
            onOpenAttachment: _actions.openAttachment,
            onRemoveAttachment: (a) => _actions.removeAttachment(path, a),
          ),
        ),
      ),
    );
  }

  /// A section's small label (Deskripsi Task, Lampiran).
  static Widget _eyebrow(BuildContext context, String text) =>
      Text(text, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant));

  Widget _body(BuildContext context, TodoItem item) {
    final done = item.children.isEmpty ? item.done : item.done && item.children.every((c) => c.done);
    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        // every piece shown is where it is changed: title, deadline, tags, attachments; "+" chips add what is missing
        TaskHeader(
          title: item.text,
          done: done,
          onToggle: () => _actions.toggle(_path, item),
          onRename: (t) => _rename(item, t),
          chips: [
            CreatorChip(by: item.by),
            if (item.due == null)
              AddChip(icon: TablerIcons.calendarEvent, label: 'Tenggat', onTap: () => _actions.pickDue(_path, item))
            else
              DueChips(
                due: item.due!,
                hasTime: item.dueHasTime,
                done: item.done,
                onDay: () => _actions.pickDate(_path, item),
                onTime: () => _actions.pickTime(_path, item),
                onLongPress: () => _actions.clearDue(_path),
              ),
            if (item.tags.isEmpty)
              AddChip(icon: Icons.sell_outlined, label: 'Tag', onTap: () => _actions.tags(_path, item))
            else
              for (final t in item.tags)
                GestureDetector(onTap: () => _actions.tags(_path, item), child: TagChip(t, color: widget.args.tags[t])),
          ],
        ),
        // subtasks nest one level: only a top-level task has them; the same tiles as in the list
        if (_path.length == 1) ...[
          ReorderableListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            onReorderItem: (from, to) => _cubit.reorderSub(item, from, to),
            children: [
              for (final (ci, c) in item.children.indexed) _subTile(item, c, ci),
            ],
          ),
          // the add row ends the branch, as on the list page
          TreeBranch(
            first: item.children.isEmpty,
            last: true,
            bottom: 8,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(40, 4, 16, 8),
              child: AddTaskCard(
                tags: widget.args.tags,
                hint: 'Subtask…',
                onSubmit: (text, due, withTime, tags) => _cubit.addSub(item, text, due: due, withTime: withTime, tags: tags),
              ),
            ),
          ),
        ],
        // below the subtasks, across the page: what the task is about and what comes with it
        // 16 on both sides of the line: above, the add-subtask row already leaves 8 (a subtask's page: the header 4)
        Padding(padding: EdgeInsets.only(top: _path.length == 1 ? 8 : 12, bottom: 16), child: const Divider(height: 1)),
        // the description: at least 150 tall, so there is room to write
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 150),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _eyebrow(context, 'Deskripsi Task'),
                const SizedBox(height: 4),
                _Description(text: item.desc, onSave: (d) => _cubit.setDescAt(_path, d)),
                // links written in the description, as cards that open them
                for (final u in linksIn(item.desc))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: LinkCard(u, onTap: () => _actions.openAttachment(TodoAttachment(url: u.toString(), name: u.host))),
                  ),
              ],
            ),
          ),
        ),
        const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Divider(height: 1)),
        // the attachments: full-width compact cards
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: _eyebrow(context, 'Lampiran'),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 16),
          child: AttachmentGrid(
            attachments: item.attachments,
            preview: _actions.preview,
            onOpen: _actions.openAttachment,
            onRemove: (a) => _actions.removeAttachment(_path, a),
            onAdd: () => _actions.attach(_path),
          ),
        ),
      ],
    );
  }
}

/// The task's optional description: written in place below the subtasks, saved when the field is left.
class _Description extends StatefulWidget {
  const _Description({required this.text, required this.onSave});
  final String text;
  final ValueChanged<String> onSave;

  @override
  State<_Description> createState() => _DescriptionState();
}

class _DescriptionState extends State<_Description> {
  late final _text = TextEditingController(text: widget.text);
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus && _text.text.trim() != widget.text) widget.onSave(_text.text);
    });
  }

  @override
  void didUpdateWidget(_Description old) {
    super.didUpdateWidget(old);
    // a change from elsewhere (Sora, another device) shows unless it is being typed here
    if (widget.text != old.text && !_focus.hasFocus) _text.text = widget.text;
  }

  @override
  void dispose() {
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: TextField(
      controller: _text,
      focusNode: _focus,
      minLines: 1,
      maxLines: null,
      keyboardType: TextInputType.multiline,
      style: Theme.of(context).textTheme.bodyMedium,
      decoration: const InputDecoration.collapsed(hintText: 'Tambahkan deskripsi…'),
      onTapOutside: (_) => _focus.unfocus(),
    ),
  );
}
