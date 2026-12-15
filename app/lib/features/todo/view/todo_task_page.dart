import 'dart:typed_data';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/readable.dart';
import '../../../l10n/l10n.dart';
import '../bloc/todo_list_cubit.dart';
import '../data/todo_item.dart';
import 'widgets/add_chip.dart';
import 'widgets/add_task_card.dart';
import 'widgets/detail_sections.dart';
import 'widgets/creator_chip.dart';
import 'widgets/due_chips.dart';
import 'widgets/tag_chip.dart';
import 'widgets/task_header.dart';
import 'widgets/todo_item_tile.dart';
import 'widgets/tree_branch.dart';
import 'package:sora/core/widgets/edge_fade.dart';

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
typedef TodoTaskArgs = ({
  TodoListCubit cubit,
  List<String> path,
  Map<String, String> tags,
  TodoTaskActions actions,
  VoidCallback onOpenList,
});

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

  void _leave() => context.pop();

  /// A breadcrumb tap: the list name goes back to the list's page, an ancestor task opens that task.
  void _openSegment(int index) {
    if (index == 0) {
      widget.args.onOpenList();
      return;
    }
    context.pushReplacement(
      '/todo/task',
      extra: (
        cubit: _cubit,
        path: _path.sublist(0, index),
        tags: widget.args.tags,
        actions: _actions,
        onOpenList: widget.args.onOpenList,
      ),
    );
  }

  /// The task went away (deleted here, on another device or by Sora): this page has nothing left to show.
  void _close() {
    if (_closing) return;
    _closing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _leave();
    });
  }

  Future<void> _rename(TodoItem item, String t) async {
    final parent = _path.sublist(0, _path.length - 1);
    setState(() => _path = [...parent, t]); // before the cubit emits, so the page finds it under its new name
    await _cubit.renameAt([...parent, item.text], t);
  }

  Future<void> _delete(TodoItem item) async {
    final l10n = context.l10n;
    final ok = await confirm(context, title: l10n.todoDeleteTaskTitle, body: l10n.todoDeleteTaskBody(item.text), action: l10n.todoDelete);
    if (!ok || !mounted) return;
    _closing = true;
    await _actions.remove(_path, item);
    if (mounted) _leave();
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
        appBar: FadeAppBar(
          title: _Breadcrumb(
            segments: [widget.args.cubit.name, ..._path],
            onTap: _openSegment,
          ),
          actions: [
            IconButton(tooltip: context.l10n.todoDelete, icon: const Icon(TablerIcons.trash), onPressed: () => _delete(item)),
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
            onTap: () => context.push(
              '/todo/task',
              extra: (
                cubit: _cubit,
                path: path,
                tags: widget.args.tags,
                actions: _actions,
                onOpenList: widget.args.onOpenList,
              ),
            ),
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
        // every piece shown is where it is changed: title, deadline, tags, attachments; "+" chips add what is missing
        TaskHeader(
          title: item.text,
          done: done,
          onToggle: () => _actions.toggle(_path, item),
          onRename: (t) => _rename(item, t),
          chips: [
            CreatorChip(by: item.by),
            if (item.due == null)
              AddChip(icon: TablerIcons.calendarEvent, label: context.l10n.todoDue, onTap: () => _actions.pickDue(_path, item))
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
              AddChip(icon: Icons.sell_outlined, label: context.l10n.todoTag, onTap: () => _actions.tags(_path, item))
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
                hint: context.l10n.todoSubtaskHint,
                onSubmit: (text, due, withTime, tags) => _cubit.addSub(item, text, due: due, withTime: withTime, tags: tags),
              ),
            ),
          ),
        ],
        // below the subtasks, across the page: what the task is about and what comes with it; above, the add-subtask
        // row already leaves 8 (a subtask's page: the header 4)
        DetailSections(
          gapAbove: _path.length == 1 ? 8 : 12,
          desc: item.desc,
          onDesc: (d) => _cubit.setDescAt(_path, d),
          attachments: item.attachments,
          preview: _actions.preview,
          onOpen: _actions.openAttachment,
          onRemove: (a) => _actions.removeAttachment(_path, a),
          onAdd: () => _actions.attach(_path),
        ),
      ],
    );
  }
}

/// The list / task / subtask trail next to the back button: ancestors are tappable, the current task is plain.
class _Breadcrumb extends StatelessWidget {
  const _Breadcrumb({required this.segments, required this.onTap});
  final List<String> segments;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < segments.length; i++) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Text('/', style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
              ),
            if (i == segments.length - 1)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Text(
                  segments[i],
                  maxLines: 1,
                  style: t.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
              )
            else
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => onTap(i),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                  child: Text(
                    segments[i],
                    maxLines: 1,
                    style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
