import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/readable.dart';
import '../bloc/todo_list_cubit.dart';
import '../data/todo_item.dart';
import 'widgets/add_task_card.dart';
import 'widgets/attachment_chip.dart';
import 'widgets/creator_chip.dart';
import 'widgets/due_chips.dart';
import 'widgets/tag_chip.dart';
import 'widgets/task_header.dart';
import 'widgets/todo_item_tile.dart';
import 'widgets/tree_branch.dart';

/// What the list card does for a task, shared with its page so both behave the same (pickers, confirms, undo).
class TodoTaskActions {
  const TodoTaskActions({
    required this.toggle,
    required this.pickDue,
    required this.clearDue,
    required this.tags,
    required this.attach,
    required this.openAttachment,
    required this.removeAttachment,
    required this.remove,
  });
  final Future<void> Function(List<String> path, TodoItem item) toggle, pickDue, tags, remove;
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

  Future<void> _rename(TodoItem item) async {
    final to = await askText(context, title: 'Ubah tugas', action: 'Simpan', initial: item.text);
    final t = to?.trim() ?? '';
    if (!mounted || t.isEmpty || t == item.text) return;
    final renamed = [..._path.sublist(0, _path.length - 1), t];
    setState(() => _path = renamed); // before the cubit emits, so the page finds it under its new name
    await _cubit.renameAt([..._path.sublist(0, _path.length - 1), item.text], t);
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
            IconButton(tooltip: 'Ubah', icon: const Icon(TablerIcons.pencil), onPressed: () => _rename(item)),
            if (item.due == null)
              IconButton(tooltip: 'Atur tenggat', icon: const Icon(TablerIcons.calendarEvent), onPressed: () => _actions.pickDue(_path, item))
            else
              PopupMenuButton<bool>(
                tooltip: 'Tenggat',
                icon: const Icon(TablerIcons.calendarEvent),
                onSelected: (clear) => clear ? _actions.clearDue(_path) : _actions.pickDue(_path, item),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: false, child: Text('Ubah tenggat')),
                  PopupMenuItem(value: true, child: Text('Hapus tenggat')),
                ],
              ),
            IconButton(tooltip: 'Tag', icon: const Icon(Icons.sell_outlined), onPressed: () => _actions.tags(_path, item)),
            IconButton(tooltip: 'Lampiran', icon: const Icon(TablerIcons.paperclip), onPressed: () => _actions.attach(_path)),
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

  Widget _body(BuildContext context, TodoItem item) {
    final done = item.children.isEmpty ? item.done : item.done && item.children.every((c) => c.done);
    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        TaskHeader(
          title: item.text,
          done: done,
          onToggle: () => _actions.toggle(_path, item),
          chips: [
            CreatorChip(by: item.by),
            if (item.due != null) DueChips(due: item.due!, hasTime: item.dueHasTime, done: item.done),
            for (final t in item.tags) TagChip(t, color: widget.args.tags[t]),
            for (final a in item.attachments)
              AttachmentChip(a, onTap: () => _actions.openAttachment(a), onLongPress: () => _actions.removeAttachment(_path, a)),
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
      ],
    );
  }
}
