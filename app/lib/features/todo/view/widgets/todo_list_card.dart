import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../core/widgets/dialogs.dart';
import '../../../calendar/data/calendar_repository.dart';
import '../../bloc/todo_list_cubit.dart';
import '../../data/todo_item.dart';
import '../../data/todo_repository.dart';
import 'add_task_card.dart';
import 'chip_row.dart';
import 'creator_chip.dart';
import 'due_chips.dart';
import 'marquee_text.dart';
import 'tag_chip.dart';
import 'todo_item_tile.dart';
import 'tree_branch.dart';

/// One list as a card; a tap shows its items below it, each in its own card: its items, add, check off, edit, swipe away, reorder, due dates, tags.
class TodoListCard extends StatelessWidget {
  const TodoListCard({
    super.key,
    required this.index,
    required this.name,
    required this.items,
    this.expanded = false,
    this.showDone = false,
    required this.tags,
    this.meta,
    required this.onToggle,
    required this.onChanged,
    required this.onDeleted,
  });

  /// Its place in the tab, for the drag handle.
  final int index;
  final String name;
  final List<TodoItem> items;
  final bool expanded;

  /// Which tab: lists with every item done (no new-task row), else the lists with something still open.
  final bool showDone;

  /// Every known tag and its colour.
  final Map<String, String> tags;

  /// This list's own deadline and tags, when it has any.
  final TodoMeta? meta;
  final VoidCallback onToggle, onDeleted;

  /// The items after a change here, for the page (which tab each list is in).
  final ValueChanged<List<TodoItem>> onChanged;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (ctx) => TodoListCubit(repo: ctx.read<TodoRepository>(), calendar: ctx.read<CalendarRepository>(), name: name, items: items),
    child: _Card(
      index: index,
      name: name,
      items: items,
      expanded: expanded,
      showDone: showDone,
      tags: tags,
      meta: meta,
      onToggle: onToggle,
      onChanged: onChanged,
      onDeleted: onDeleted,
    ),
  );
}

class _Card extends StatefulWidget {
  const _Card({
    required this.index,
    required this.name,
    required this.items,
    required this.expanded,
    required this.showDone,
    required this.tags,
    this.meta,
    required this.onToggle,
    required this.onChanged,
    required this.onDeleted,
  });
  final int index;
  final String name;
  final List<TodoItem> items;
  final bool expanded, showDone;
  final Map<String, String> tags;
  final TodoMeta? meta;
  final VoidCallback onToggle, onDeleted;
  final ValueChanged<List<TodoItem>> onChanged;

  @override
  State<_Card> createState() => _CardState();
}

class _CardState extends State<_Card> {
  /// The item being edited in place (by its text), if any.
  /// The item edited in place, by its path (see [TodoListCubit.changeAt]).
  String? _editPath;

  /// The task whose inline "Subtask…" card is open (the first one; once it has children the card stays).
  String? _addingSub;

  static String _pathKey(List<String> path) => path.join('\u0000');

  TodoListCubit get _cubit => context.read<TodoListCubit>();

  /// The most urgent colour among still-open tasks: red beats amber, then the normal accent (null).
  static Color? _accent(List<TodoItem> items) {
    var amber = false;
    for (final i in items) {
      if (i.done) continue;
      final c = dueColor(i.due);
      if (c == Colors.redAccent) return c;
      amber = amber || c == Colors.amber;
    }
    return amber ? Colors.amber : null;
  }

  /// A list belongs to one tab as a whole: the done tab when every item is done.
  bool _belongs(List<TodoItem> items) => (items.isNotEmpty && items.every((i) => i.done)) == widget.showDone;

  /// Shown in this tab. A list leaving it (its last item checked) stays a moment, so the check is seen, then folds
  /// away; one arriving unfolds.
  late bool _here = _belongs(_cubit.state.items);
  Timer? _leave;

  void _follow(List<TodoItem> items) {
    if (_belongs(items)) {
      _leave?.cancel();
      _leave = null;
      if (!_here) setState(() => _here = true);
    } else if (_here && _leave == null) {
      _leave = Timer(const Duration(milliseconds: 600), () {
        _leave = null;
        if (mounted) setState(() => _here = false);
      });
    }
  }

  @override
  void didUpdateWidget(_Card old) {
    super.didUpdateWidget(old);
    // a fresh copy from the server (a refresh)
    if (widget.items != old.items) _cubit.sync(widget.items);
  }

  @override
  void dispose() {
    _leave?.cancel();
    super.dispose();
  }

  Future<void> _pickDueAt(List<String> path, TodoItem item) async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: item.due ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 10),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(item.due ?? now));
    final at = time == null ? day : DateTime(day.year, day.month, day.day, time.hour, time.minute);
    await _cubit.setDueAt(path, at, withTime: time != null);
  }

  /// A task's actions, at any depth: edit, due date, tags, subtask, delete.
  Future<void> _actionsAt(List<String> path, TodoItem item, int index, {bool canAddSub = true}) async {
    final pick = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(leading: const Icon(TablerIcons.pencil), title: const Text('Ubah'), onTap: () => Navigator.pop(ctx, 'edit')),
            ListTile(
              leading: const Icon(TablerIcons.calendarEvent),
              title: Text(item.due == null ? 'Atur tenggat' : 'Ubah tenggat'),
              onTap: () => Navigator.pop(ctx, 'due'),
            ),
            if (item.due != null)
              ListTile(leading: const Icon(TablerIcons.calendarOff), title: const Text('Hapus tenggat'), onTap: () => Navigator.pop(ctx, 'clear')),
            ListTile(leading: const Icon(Icons.sell_outlined), title: const Text('Tag'), onTap: () => Navigator.pop(ctx, 'tags')),
            if (canAddSub)
              ListTile(leading: const Icon(Icons.subdirectory_arrow_right), title: const Text('Subtask'), onTap: () => Navigator.pop(ctx, 'sub')),
            ListTile(leading: const Icon(TablerIcons.trash), title: const Text('Hapus'), onTap: () => Navigator.pop(ctx, 'remove')),
          ],
        ),
      ),
    );
    if (!mounted) return;
    switch (pick) {
      case 'edit':
        setState(() => _editPath = _pathKey(path));
      case 'due':
        await _pickDueAt(path, item);
      case 'clear':
        await _cubit.setDueAt(path, null);
      case 'tags':
        final chosen = await showTagSheet(context, tags: widget.tags, selected: item.tags.toSet());
        if (chosen != null && mounted) await _cubit.setTagsAt(path, chosen.toList());
      case 'sub':
        setState(() => _addingSub = item.text);
      case 'remove':
        final ok = await confirm(context, title: 'Hapus tugas?', body: '"${item.text}" akan dihapus.', action: 'Hapus');
        if (ok && mounted) _removeAt(item, path, index);
    }
  }

  /// The same outline wash the [TreeBranch] rows use, for the trunk that runs beside children.
  Color get _trunkColor => Color.alphaBlend(
    Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.5),
    Theme.of(context).scaffoldBackgroundColor,
  );

  /// A subtask: the same card, chips, actions and drag handle as a top-level task, on its own branch one
  /// indent in (line 52, card 64 — both 12 in from the parent's line and card, like 28/40 at the root).
  Widget _subTile(TodoItem parent, TodoItem child, int index, {required bool last}) {
    final path = [parent.text, child.text];
    final key = _pathKey(path);
    return TreeBranch(
      key: ValueKey('s:$key'),
      last: last,
      lineX: 52,
      cardX: 64,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(64, 4, 16, 4),
        child: Dismissible(
          key: ValueKey('d:$key'),
          onDismissed: (_) => _removeAt(child, path, index),
          background: Card(margin: EdgeInsets.zero, color: Theme.of(context).colorScheme.errorContainer),
          child: TodoItemTile(
            item: child,
            index: index,
            tagColors: widget.tags,
            editing: _editPath == key,
            onToggle: () => _cubit.toggleAt(path),
            onTap: () => _actionsAt(path, child, index, canAddSub: false),
            onEditMode: () => setState(() => _editPath = _editPath == key ? null : key),
            onRename: (t) {
              setState(() => _editPath = null);
              _cubit.renameAt(path, t);
            },
          ),
        ),
      ),
    );
  }

  /// The subtask add card, on the children's branch, so it reads as the last row of that family.
  Widget _addSubTile(TodoItem parent, {required bool first}) => TreeBranch(
    first: first,
    last: true,
    lineX: 52,
    cardX: 64,
    bottom: 8,
    child: Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(64, 4, 16, 8),
      child: AddTaskCard(
        tags: widget.tags,
        hint: 'Subtask…',
        onSubmit: (text, due, withTime, tags) =>
            _cubit.addSub(parent, text, due: due, withTime: withTime, tags: tags),
      ),
    ),
  );

  /// A task's check box marks all its subtasks too, like a list's (after asking).
  Future<void> _setAllSub(TodoItem item, bool done) async {
    final ok = await confirm(
      context,
      title: done ? 'Tandai semua subtask selesai?' : 'Tandai semua subtask belum selesai?',
      body: '${item.children.length} subtask di "${item.text}" ikut berubah.',
      action: 'Tandai',
    );
    if (ok) await _cubit.setAllSub(item, done);
  }

  /// Removed now, with a way to undo it back into its place.
  void _removeAt(TodoItem item, List<String> path, int index) {
    _cubit.removeAt(path);
    final parent = path.sublist(0, path.length - 1);
    final m = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    m.showSnackBar(
      SnackBar(
        content: Text('"${item.text}" dihapus'),
        action: SnackBarAction(label: 'Urungkan', onPressed: () => _cubit.restoreAt(parent, item, index)),
      ),
    );
  }

  Future<void> _setAll(bool done, int count) async {
    final ok = await confirm(
      context,
      title: done ? 'Tandai semua selesai?' : 'Tandai semua belum selesai?',
      body: done
          ? 'Semua $count subtugas di "${widget.name}" akan ditandai selesai.'
          : 'Semua $count subtugas di "${widget.name}" akan ditandai belum selesai.',
      action: 'Tandai',
    );
    if (ok) await _cubit.setAllDone(done);
  }

  @override
  Widget build(BuildContext context) => BlocConsumer<TodoListCubit, TodoListState>(
    listenWhen: (a, b) => a.messageId != b.messageId || a.deleted != b.deleted || a.items != b.items,
    listener: (context, s) {
      if (s.deleted) return widget.onDeleted();
      if (s.items != widget.items) widget.onChanged(s.items);
      _follow(s.items);
      if (s.message != null) toast(context, s.message!);
    },
    builder: (context, s) => ClipRect(
      child: AnimatedAlign(
        alignment: Alignment.topCenter,
        heightFactor: _here ? 1 : 0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
        child: AnimatedOpacity(opacity: _here ? 1 : 0, duration: const Duration(milliseconds: 300), child: _content(context, s)),
      ),
    ),
  );

  Widget _content(BuildContext context, TodoListState s) {
    return Column(
      children: [
        Card(
          // card edge at 16, under the back button
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            // check box: 18 px box centred in a 48 px tap target, start 1 puts it 16 inside the card
            contentPadding: const EdgeInsetsDirectional.only(start: 1, end: 4),
            // the box's 15 px inset on its right too: gap 1 leaves 16 between box and text, like the card's padding
            horizontalTitleGap: 1,
            // checked when every item is done; a tap marks them all (after asking)
            leading: Checkbox(
              shape: const CircleBorder(),
              value: s.items.isNotEmpty && s.items.every((i) => i.done),
              onChanged: s.items.isEmpty ? null : (v) => _setAll(v ?? false, s.items.length),
            ),
            title: MarqueeText(widget.name),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: ChipRow(
                children: [
                  CreatorChip(by: widget.meta?.by),
                  if (widget.meta?.due != null) DueChips(due: widget.meta!.due!, hasTime: widget.meta!.dueHasTime),
                  for (final t in widget.meta?.tags ?? const <String>[]) TagChip(t, color: widget.tags[t]),
                ],
              ),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // keep the ring clear of the title and chips: the tile's own gap is tight for the check box
                const SizedBox(width: 12),
                SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(
                    value: s.items.isEmpty ? 0 : s.items.where((i) => i.done).length / s.items.length,
                    strokeWidth: 3,
                    strokeCap: StrokeCap.round,
                    color: _accent(s.items),
                    // the count is not written out any more; screen readers still say it
                    semanticsLabel: '${s.items.where((i) => i.done).length} dari ${s.items.length} selesai',
                    backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
                  ),
                ),
                // drags the list, like a task's handle
                ReorderableDragStartListener(
                  index: widget.index,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    // a quiet handle: the same colour as the tree lines
                    child: Icon(TablerIcons.gripVertical, color: Theme.of(context).colorScheme.outlineVariant),
                  ),
                ),
              ],
            ),
            onTap: widget.onToggle,
          ),
        ),
        // opening and closing slide (accordion)
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeInOut,
          alignment: Alignment.topCenter,
          child: !widget.expanded
              ? const SizedBox(width: double.infinity)
              : Column(
                  children: [
                    ReorderableListView(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      // dragged by each item's handle: a long press edits instead
                      buildDefaultDragHandles: false,
                      onReorderItem: _cubit.reorder,
                      children: [
                        for (var i = 0; i < s.items.length; i++)
                          Column(
                            key: ValueKey('$i:${s.items[i].text}'),
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              TreeBranch(
                                first: i == 0,
                                last: widget.showDone && i == s.items.length - 1, // else the new-task row is last
                                child: Padding(
                                  padding: const EdgeInsetsDirectional.fromSTEB(40, 4, 16, 4),
                                  child: Dismissible(
                                    key: ValueKey('d$i:${s.items[i].text}'),
                                    onDismissed: (_) => _removeAt(s.items[i], [s.items[i].text], i),
                                    background: Card(margin: EdgeInsets.zero, color: Theme.of(context).colorScheme.errorContainer),
                                    child: TodoItemTile(
                                      item: s.items[i],
                                      index: i,
                                      tagColors: widget.tags,
                                      editing: _editPath == _pathKey([s.items[i].text]),
                                      // a task with subtasks behaves like a list: progress, fold, mark-all
                                      progress: s.items[i].children.isEmpty
                                          ? null
                                          : s.items[i].children.where((c) => c.done).length / s.items[i].children.length,
                                      progressColor: _accent(s.items[i].children),
                                      progressLabel:
                                          '${s.items[i].children.where((c) => c.done).length} dari ${s.items[i].children.length} subtask selesai',
                                      onToggle: s.items[i].children.isEmpty
                                          ? () => _cubit.toggleAt([s.items[i].text])
                                          : () => _setAllSub(
                                              s.items[i],
                                              !(s.items[i].done && s.items[i].children.every((c) => c.done)),
                                            ),
                                      onTap: () => _actionsAt([s.items[i].text], s.items[i], i),
                                      onEditMode: () => setState(() {
                                        final k = _pathKey([s.items[i].text]);
                                        _editPath = _editPath == k ? null : k;
                                      }),
                                      onRename: (t) {
                                        setState(() => _editPath = null);
                                        _cubit.renameAt([s.items[i].text], t);
                                      },
                                    ),
                                  ),
                                ),
                              ),
                              // the children hang from their own guide (52), 24 in from the task card (40);
                              // the root trunk (28) keeps running beside them when a sibling or add row follows
                              if (s.items[i].children.isNotEmpty)
                                Stack(
                                  children: [
                                    if (!(widget.showDone && i == s.items.length - 1))
                                      Positioned(
                                        left: 28 - 0.75,
                                        top: 0,
                                        bottom: 0,
                                        child: Container(width: 1.5, color: _trunkColor),
                                      ),
                                    Column(
                                      children: [
                                        ReorderableListView(
                                          shrinkWrap: true,
                                          physics: const NeverScrollableScrollPhysics(),
                                          buildDefaultDragHandles: false,
                                          onReorderItem: (from, to) => _cubit.reorderSub(s.items[i], from, to),
                                          children: [
                                            for (var ci = 0; ci < s.items[i].children.length; ci++)
                                              _subTile(s.items[i], s.items[i].children[ci], ci, last: false),
                                          ],
                                        ),
                                        _addSubTile(s.items[i], first: false),
                                      ],
                                    ),
                                  ],
                                )
                              else if (_addingSub == s.items[i].text)
                                _addSubTile(s.items[i], first: true),
                            ],
                          ),
                      ],
                    ),
                    // a new task: the same card as a task, its text typed in place
                    if (!widget.showDone)
                      TreeBranch(
                        first: s.items.isEmpty,
                        last: true,
                        bottom: 8,
                        child: Padding(
                          padding: const EdgeInsetsDirectional.fromSTEB(40, 4, 16, 8),
                          child: AddTaskCard(
                            tags: widget.tags,
                            onSubmit: (text, due, withTime, tags) =>
                                _cubit.add(text, due: due, withTime: withTime, tags: tags),
                          ),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

