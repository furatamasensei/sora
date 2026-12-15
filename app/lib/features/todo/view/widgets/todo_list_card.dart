import 'dart:async';
import '../../../../core/platform.dart';
import '../../data/open_attachment.dart';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/layout/adaptive_sheet.dart';
import '../../../../core/widgets/dialogs.dart';
import '../../../../l10n/l10n.dart';
import '../../../assistant/bloc/engine_cubit.dart';
import '../../../calendar/data/calendar_repository.dart';
import '../../../reminders/reminder_permission.dart';
import '../../bloc/todo_list_cubit.dart';
import '../../bloc/todo_lists_cubit.dart';
import '../../data/todo_filter.dart';
import '../../data/todo_item.dart';
import '../../data/todo_repository.dart';
import '../todo_task_page.dart';
import 'add_chip.dart';
import 'add_task_card.dart';
import 'chip_row.dart';
import 'creator_chip.dart';
import 'detail_sections.dart';
import 'due_chips.dart';
import 'marquee_text.dart';
import 'tag_chip.dart';
import 'task_header.dart';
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
    this.cubit,
    this.page = false,
    this.onMeta,
    this.filter = const TodoFilter(),
    this.flat = false,
    this.showHandle = true,
    this.initialTask,
  });

  /// The drag handle: only where the card sits in a [ReorderableListView] (a phone's single column).
  final bool showHandle;

  /// A task to open as soon as the card is a page (from a search result or a reminder).
  final List<String>? initialTask;

  /// The main to-do (`_inbox`): no list header, its tasks shown as top-level cards, each in the tab it belongs to.
  final bool flat;

  /// The overview's filter, applied to the tasks too.
  final TodoFilter filter;

  /// On the list's page: its meta (deadline, tags, description, attachments) changed.
  final ValueChanged<TodoMeta>? onMeta;

  /// The list's page shows the card's own cubit, not a second one.
  final TodoListCubit? cubit;

  /// On the list's page: a page header instead of the card, always open, never folding out of a tab.
  final bool page;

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
  Widget build(BuildContext context) {
    final card = _Card(
      index: index,
      name: name,
      items: items,
      expanded: expanded || page || flat,
      page: page,
      flat: flat,
      showDone: showDone,
      tags: tags,
      meta: meta,
      onToggle: onToggle,
      onChanged: onChanged,
      onDeleted: onDeleted,
      onMeta: onMeta,
      filter: filter,
      showHandle: showHandle,
      initialTask: initialTask,
    );
    if (cubit != null) return BlocProvider.value(value: cubit!, child: card);
    return BlocProvider(
      create: (ctx) => TodoListCubit(repo: ctx.read<TodoRepository>(), calendar: ctx.read<CalendarRepository>(), name: name, items: items),
      child: card,
    );
  }
}

class _Card extends StatefulWidget {
  const _Card({
    this.page = false,
    this.flat = false,
    this.onMeta,
    this.filter = const TodoFilter(),
    this.showHandle = true,
    this.initialTask,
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
  final bool expanded, showDone, page, flat;
  final List<String>? initialTask;
  final bool showHandle;
  final ValueChanged<TodoMeta>? onMeta;
  final TodoFilter filter;
  final Map<String, String> tags;
  final TodoMeta? meta;
  final VoidCallback onToggle, onDeleted;
  final ValueChanged<List<TodoItem>> onChanged;

  @override
  State<_Card> createState() => _CardState();
}

class _CardState extends State<_Card> {
  @override
  void initState() {
    super.initState();
    final task = widget.initialTask;
    if (task != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openTask(task);
      });
    }
  }

  /// The item being edited in place (by its text), if any.
  /// The item edited in place, by its path (see [TodoListCubit.changeAt]).
  String? _editPath;

  /// The task whose inline "Subtask…" card is open (the first one; once it has children the card stays).
  String? _addingSub;

  /// Tasks whose subtasks are shown (by text); folded by default, so opening a list shows only its tasks.
  final _openSubs = <String>{};

  /// A done list grows without end: the card draws a page of rows and the rest on request (a card inside the page's
  /// own scroll cannot page by scrolling).
  int _shownRows = _rows;
  static const _rows = 40;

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
  // the main to-do stays in both tabs: each of its tasks is shown in the tab it belongs to
  bool _belongs(List<TodoItem> items) => widget.flat || (items.isNotEmpty && items.every((i) => i.done)) == widget.showDone;

  /// A task row: under the list's trunk, or (main to-do) a card of its own at the top level.
  Widget _branch({required bool first, required bool last, required Widget child}) => widget.flat
      ? Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4), child: child)
      : TreeBranch(first: first, last: last, child: Padding(padding: const EdgeInsetsDirectional.fromSTEB(40, 4, 16, 4), child: child));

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

  /// A due date is saved after the dialogs close: the messenger and engine are taken now, the ask runs then.
  VoidCallback _reminderAsk() {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    final engine = context.read<EngineCubit>().engine;
    return () => askReminderNotification(engine, messenger, l10n);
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
    final ask = _reminderAsk();
    await _cubit.setDueAt(path, at, withTime: time != null);
    ask();
  }

  /// Only the day; a set time stays.
  Future<void> _pickDateAt(List<String> path, TodoItem item) async {
    final now = DateTime.now();
    final d = item.due ?? now;
    final day = await showDatePicker(context: context, initialDate: d, firstDate: DateTime(now.year - 1), lastDate: DateTime(now.year + 10));
    if (day == null || !mounted) return;
    final at = item.dueHasTime ? DateTime(day.year, day.month, day.day, d.hour, d.minute) : day;
    final ask = _reminderAsk();
    await _cubit.setDueAt(path, at, withTime: item.dueHasTime);
    ask();
  }

  /// Only the time, on the set day (today when there is none).
  Future<void> _pickTimeAt(List<String> path, TodoItem item) async {
    final d = item.due ?? DateTime.now();
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(d));
    if (time == null || !mounted) return;
    final ask = _reminderAsk();
    await _cubit.setDueAt(path, DateTime(d.year, d.month, d.day, time.hour, time.minute));
    ask();
  }

  /// A task's actions, at any depth: edit, due date, tags, subtask, delete.
  Future<void> _actionsAt(List<String> path, TodoItem item, int index, {bool canAddSub = true}) async {
    final l10n = context.l10n;
    final pick = await showAdaptiveSheet<String>(
      context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(leading: const Icon(TablerIcons.pencil), title: Text(l10n.todoEdit), onTap: () => Navigator.pop(ctx, 'edit')),
            ListTile(
              leading: const Icon(TablerIcons.calendarEvent),
              title: Text(item.due == null ? l10n.todoSetDue : l10n.todoChangeDue),
              onTap: () => Navigator.pop(ctx, 'due'),
            ),
            if (item.due != null)
              ListTile(leading: const Icon(TablerIcons.calendarOff), title: Text(l10n.todoClearDue), onTap: () => Navigator.pop(ctx, 'clear')),
            ListTile(leading: const Icon(Icons.sell_outlined), title: Text(l10n.todoTag), onTap: () => Navigator.pop(ctx, 'tags')),
            ListTile(leading: const Icon(TablerIcons.paperclip), title: Text(l10n.todoAttachment), onTap: () => Navigator.pop(ctx, 'att')),
            if (canAddSub)
              ListTile(leading: const Icon(Icons.subdirectory_arrow_right), title: Text(l10n.todoSubtask), onTap: () => Navigator.pop(ctx, 'sub')),
            ListTile(leading: const Icon(TablerIcons.trash), title: Text(l10n.todoDelete), onTap: () => Navigator.pop(ctx, 'remove')),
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
      case 'att':
        await _attach(path);
      case 'sub':
        setState(() {
          _addingSub = item.text;
          _openSubs.add(item.text);
        });
      case 'remove':
        final ok = await confirm(
          context,
          title: l10n.todoDeleteTaskTitle,
          body: l10n.todoDeleteTaskBody(item.text),
          action: l10n.todoDelete,
        );
        if (ok && mounted) _removeAt(item, path, index);
    }
  }

  TodoRepository get _repo => context.read<TodoRepository>();

  /// What the server takes, by file extension (the picker gives names, not types).
  static const _mimes = {
    'pdf': 'application/pdf',
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'webp': 'image/webp',
    'mp3': 'audio/mpeg',
    'm4a': 'audio/mp4',
    'aac': 'audio/aac',
    'ogg': 'audio/ogg',
    'wav': 'audio/wav',
    'webm': 'audio/webm',
  };
  static const _maxBytes = 10 * 1024 * 1024;

  /// Adds a file to the task at `path`: the system's file picker, then an upload to the server. (Links go in the
  /// description; the task page shows them as cards.)
  Future<void> _attach(List<String> path) async {
    final a = await _pickUpload();
    if (a != null && mounted) await _cubit.addAttachmentAt(path, a);
  }

  /// The system file picker, then the upload; null when nothing was picked or it failed (it says why).
  Future<TodoAttachment?> _pickUpload() async {
    final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: _mimes.keys.toList());
    if (!mounted || picked.isEmpty) return null;
    final f = picked.first;
    final mime = _mimes[f.extension?.toLowerCase()];
    if (mime == null) {
      toast(context, context.l10n.todoUnsupportedFile);
      return null;
    }
    final size = await f.length();
    if (!mounted) return null;
    if (size == null || size > _maxBytes) {
      toast(context, context.l10n.todoFileTooLarge);
      return null;
    }
    toast(context, context.l10n.todoUploading(f.name));
    final a = await _repo.uploadAttachment(f.name, mime, await f.readAsBytes());
    if (mounted && a == null) toast(context, context.l10n.todoUploadFailed(f.name));
    return a;
  }

  // --- the list's own deadline, tags, description and attachments (its page) ---

  TodoMeta get _meta => widget.meta ?? const TodoMeta();
  void _setMeta(TodoMeta m) => widget.onMeta?.call(m);

  Future<void> _listDue({bool day = true, bool time = true}) async {
    final now = DateTime.now();
    final cur = _meta.due;
    final d = cur ?? now;
    var at = cur;
    var hasTime = cur == null ? false : _meta.dueHasTime;
    if (day) {
      final picked = await showDatePicker(context: context, initialDate: d, firstDate: DateTime(now.year - 1), lastDate: DateTime(now.year + 10));
      if (picked == null || !mounted) return;
      at = hasTime ? DateTime(picked.year, picked.month, picked.day, d.hour, d.minute) : picked;
    }
    if (time) {
      final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(at ?? d));
      if (!mounted) return;
      if (t != null) {
        final base = at ?? d;
        at = DateTime(base.year, base.month, base.day, t.hour, t.minute);
        hasTime = true;
      } else if (!day) {
        return;
      }
    }
    _setMeta(_meta.copyWith(due: () => at, dueHasTime: hasTime));
  }

  Future<void> _listTags() async {
    final chosen = await showTagSheet(context, tags: widget.tags, selected: _meta.tags.toSet());
    if (chosen != null && mounted) _setMeta(_meta.copyWith(tags: chosen.toList()));
  }

  Future<void> _listAttach() async {
    final a = await _pickUpload();
    if (a != null && mounted) _setMeta(_meta.copyWith(attachments: [..._meta.attachments, a]));
  }

  Future<void> _listUnattach(TodoAttachment a) async {
    final l10n = context.l10n;
    final ok = await confirm(
      context,
      title: l10n.todoDeleteAttachmentTitle,
      body: l10n.todoDeleteAttachmentListBody(a.name),
      action: l10n.todoDelete,
    );
    if (!ok || !mounted) return;
    _setMeta(_meta.copyWith(attachments: _meta.attachments.where((x) => x != a).toList()));
    if (a.id != null) await _repo.deleteAttachment(a.id!);
  }

  /// A link opens in the browser; a file is downloaded to the temp folder and opened by the system.
  Future<void> _openAttachment(TodoAttachment a) async {
    if (a.isLink) {
      if (!await launchUrl(Uri.parse(a.url!), mode: LaunchMode.externalApplication) && mounted) {
        toast(context, context.l10n.todoLinkOpenFailed);
      }
      return;
    }
    final bytes = await _repo.downloadAttachment(a);
    if (!mounted) return;
    if (bytes == null) return toast(context, context.l10n.todoAttachmentFetchFailed);
    final path = await saveTemp('${a.id}-${a.name.replaceAll(RegExp(r'[/\\]'), '_')}', bytes);
    if (!mounted) return;
    if (path == null) return toast(context, context.l10n.todoNoAppToOpen(a.name));
    if (!await openFile(path, a.mime ?? '') && mounted) toast(context, context.l10n.todoNoAppToOpen(a.name));
  }

  Future<void> _removeAttachment(List<String> path, TodoAttachment a) async {
    final l10n = context.l10n;
    final ok = await confirm(
      context,
      title: l10n.todoDeleteAttachmentTitle,
      body: l10n.todoDeleteAttachmentTaskBody(a.name),
      action: l10n.todoDelete,
    );
    if (!ok || !mounted) return;
    if (await _cubit.removeAttachmentAt(path, a) && a.id != null) await _repo.deleteAttachment(a.id!);
  }

  /// The same pickers, confirms and undo as the list, for the task's page.
  TodoTaskActions get _taskActions => TodoTaskActions(
    toggle: (path, item) => item.children.isEmpty
        ? _cubit.toggleAt(path).then((_) {})
        : _setAllSub(item, !(item.done && item.children.every((c) => c.done))),
    pickDue: _pickDueAt,
    pickDate: _pickDateAt,
    pickTime: _pickTimeAt,
    preview: _repo.preview,
    clearDue: (path) => _cubit.setDueAt(path, null),
    tags: (path, item) async {
      final chosen = await showTagSheet(context, tags: widget.tags, selected: item.tags.toSet());
      if (chosen != null && mounted) await _cubit.setTagsAt(path, chosen.toList());
    },
    attach: _attach,
    openAttachment: _openAttachment,
    removeAttachment: _removeAttachment,
    remove: (path, item) async {
      final siblings = path.length == 1 ? _cubit.state.items : itemAt(_cubit.state.items, path.sublist(0, 1))?.children ?? const [];
      _removeAt(item, path, siblings.indexWhere((i) => i.text == item.text).clamp(0, siblings.length));
    },
  );

  void _openTask(List<String> path) => context.push(
    '/todo/task',
    extra: (
      cubit: _cubit,
      path: path,
      tags: widget.tags,
      actions: _taskActions,
      onOpenList: () => _openList(replace: true),
    ),
  );

  /// Files kept on the server by a task and its subtasks.
  static Iterable<String> _fileIds(TodoItem i) => [
    for (final a in i.attachments)
      if (a.id != null) a.id!,
    for (final c in i.children) ..._fileIds(c),
  ];

  /// The same outline wash the [TreeBranch] rows use, for the trunk that runs beside children.
  Color get _trunkColor => Theme.of(context).dividerColor;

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
            showHandle: !_filtering,
            tagColors: widget.tags,
            editing: _editPath == key,
            onToggle: () => _cubit.toggleAt(path),
            onTap: () => _openTask(path),
            onOpenAttachment: _openAttachment,
            onRemoveAttachment: (a) => _removeAttachment(path, a),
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
        hint: context.l10n.todoSubtaskHint,
        onSubmit: (text, due, withTime, tags) =>
            _cubit.addSub(parent, text, due: due, withTime: withTime, tags: tags),
      ),
    ),
  );

  /// A task's check box marks all its subtasks too, like a list's (after asking).
  Future<void> _setAllSub(TodoItem item, bool done) async {
    final l10n = context.l10n;
    final ok = await confirm(
      context,
      title: done ? l10n.todoMarkAllSubtasksDone : l10n.todoMarkAllSubtasksOpen,
      body: l10n.todoMarkAllSubtasksBody(item.children.length, item.text),
      action: l10n.todoMark,
    );
    if (ok) await _cubit.setAllSub(item, done);
  }

  /// Removed now, with a way to undo it back into its place.
  void _removeAt(TodoItem item, List<String> path, int index) {
    _cubit.removeAt(path);
    final parent = path.sublist(0, path.length - 1);
    final m = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    final repo = _repo;
    final closed = m.showSnackBar(
      SnackBar(
        content: Text(context.l10n.todoTaskDeleted(item.text)),
        persist: false,
        action: SnackBarAction(label: context.l10n.todoUndo, onPressed: () => _cubit.restoreAt(parent, item, index)),
      ),
    ).closed;
    // its files go only once undo is no longer possible
    closed.then((r) {
      if (r != SnackBarClosedReason.action) _fileIds(item).forEach(repo.deleteAttachment);
    });
  }

  Future<void> _setAll(bool done, int count) async {
    final l10n = context.l10n;
    final ok = await confirm(
      context,
      title: done ? l10n.todoMarkAllDone : l10n.todoMarkAllOpen,
      body: done ? l10n.todoMarkAllDoneBody(count, widget.name) : l10n.todoMarkAllOpenBody(count, widget.name),
      action: l10n.todoMark,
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
      if (s.message != null) toast(context, context.l10n.todoSaveFailed);
    },
    builder: (context, s) => widget.page ? _content(context, s) : ClipRect(
      child: AnimatedAlign(
        alignment: Alignment.topCenter,
        heightFactor: _here ? 1 : 0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
        child: AnimatedOpacity(opacity: _here ? 1 : 0, duration: const Duration(milliseconds: 300), child: _content(context, s)),
      ),
    ),
  );

  /// The list's page: the same rows as the card, under the page header.
  void _openList({bool replace = false}) {
    final args = (
      cubit: _cubit,
      lists: context.read<TodoListsCubit>(),
      name: widget.name,
      tags: widget.tags,
      showDone: widget.showDone,
      onChanged: widget.onChanged,
      task: null,
    );
    if (replace) {
      context.go('/todo/list', extra: args);
    } else {
      context.push('/todo/list', extra: args);
    }
  }

  /// The overview's filter is on: rows are narrowed to what matches.
  bool get _filtering => widget.filter.isActive;

  Widget _content(BuildContext context, TodoListState s) {
    final now = DateTime.now();
    final shown = [
      for (final p in widget.filter.visibleItems(s.items, listMatches: widget.filter.matchesMeta(s.items, widget.meta, now), now: now))
        if (!widget.flat || s.items[p.$1].done == widget.showDone) p,
    ];
    // the rows built now; the rest of a long (done) list waits for its button below
    final rows = shown.length > _shownRows ? shown.sublist(0, _shownRows) : shown;
    return Column(
      children: [
        if (widget.page)
          TaskHeader(
            title: widget.name,
            done: s.items.isNotEmpty && s.items.every((i) => i.done),
            onToggle: s.items.isEmpty ? null : () => _setAll(!s.items.every((i) => i.done), s.items.length),
            // the same tap points as a task's page
            chips: [
              CreatorChip(by: _meta.by),
              if (_meta.due == null)
                AddChip(icon: TablerIcons.calendarEvent, label: context.l10n.todoDue, onTap: _listDue)
              else
                DueChips(
                  due: _meta.due!,
                  hasTime: _meta.dueHasTime,
                  onDay: () => _listDue(time: false),
                  onTime: () => _listDue(day: false),
                  onLongPress: () => _setMeta(_meta.copyWith(due: () => null)),
                ),
              if (_meta.tags.isEmpty)
                AddChip(icon: Icons.sell_outlined, label: context.l10n.todoTag, onTap: _listTags)
              else
                for (final t in _meta.tags) GestureDetector(onTap: _listTags, child: TagChip(t, color: widget.tags[t])),
            ],
          )
        else if (!widget.flat)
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
                // the ring opens the list in place, like a task's ring; its target grows left (the 12 gap that keeps it
                // clear of the title) and up/down only, so it stays where it was
                Semantics(
                  button: true,
                  label: context.l10n.todoOpenList,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onToggle,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 12, top: 15, bottom: 15),
                      child: SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(
                          value: s.items.isEmpty ? 0 : s.items.where((i) => i.done).length / s.items.length,
                          strokeWidth: 3,
                          strokeCap: StrokeCap.round,
                          color: _accent(s.items),
                          // the count is not written out any more; screen readers still say it
                          semanticsLabel: context.l10n.todoProgress(
                            s.items.where((i) => i.done).length,
                            s.items.length,
                          ),
                          backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
                        ),
                      ),
                    ),
                  ),
                ),
                // drags the list, like a task's handle
                if (widget.showHandle)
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
            onTap: _openList,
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
                        for (final (n, (i, shownItem)) in rows.indexed)
                          Column(
                            key: ValueKey('$i:${s.items[i].text}'),
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _branch(
                                first: n == 0,
                                last: widget.showDone && n == rows.length - 1, // else the new-task row is last
                                child: Dismissible(
                                    key: ValueKey('d$i:${s.items[i].text}'),
                                    onDismissed: (_) => _removeAt(s.items[i], [s.items[i].text], i),
                                    background: Card(margin: EdgeInsets.zero, color: Theme.of(context).colorScheme.errorContainer),
                                    child: TodoItemTile(
                                      item: s.items[i],
                                      index: i,
                                      // filtered rows do not map onto the full order: no dragging then
                                      showHandle: !_filtering,
                                      tagColors: widget.tags,
                                      editing: _editPath == _pathKey([s.items[i].text]),
                                      // a task with subtasks behaves like a list: progress, fold, mark-all
                                      progress: s.items[i].children.isEmpty
                                          ? null
                                          : s.items[i].children.where((c) => c.done).length / s.items[i].children.length,
                                      progressColor: _accent(s.items[i].children),
                                      progressLabel: context.l10n.todoSubtaskProgress(
                                        s.items[i].children.where((c) => c.done).length,
                                        s.items[i].children.length,
                                      ),
                                      onToggle: s.items[i].children.isEmpty
                                          ? () => _cubit.toggleAt([s.items[i].text])
                                          : () => _setAllSub(
                                              s.items[i],
                                              !(s.items[i].done && s.items[i].children.every((c) => c.done)),
                                            ),
                                      onOpenAttachment: _openAttachment,
                                      onRemoveAttachment: (a) => _removeAttachment([s.items[i].text], a),
                                      // a tap opens the task's page; the ring folds its subtasks
                                      onTap: () => _openTask([s.items[i].text]),
                                      onFold: () => setState(() {
                                        final t = s.items[i].text;
                                        if (!_openSubs.remove(t)) _openSubs.add(t);
                                      }),
                                      onLongPress: s.items[i].children.isEmpty
                                          ? null
                                          : () => _actionsAt([s.items[i].text], s.items[i], i),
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
                              // the children hang from their own guide (52), 24 in from the task card (40);
                              // the root trunk (28) keeps running beside them when a sibling or add row follows
                              // a filter opens the tasks whose subtasks it shows
                              if (shownItem.children.isNotEmpty && (_openSubs.contains(s.items[i].text) || _filtering))
                                Stack(
                                  children: [
                                    if (!(widget.showDone && n == rows.length - 1))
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
                                            for (final c in shownItem.children)
                                              _subTile(s.items[i], c, s.items[i].children.indexOf(c), last: false),
                                          ],
                                        ),
                                        _addSubTile(s.items[i], first: false),
                                      ],
                                    ),
                                  ],
                                )
                              else if (s.items[i].children.isEmpty && _addingSub == s.items[i].text)
                                _addSubTile(s.items[i], first: true),
                            ],
                          ),
                      ],
                    ),
                    // the rest of a long list, on request
                    if (shown.length > _shownRows)
                      Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(40, 0, 16, 8),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: () => setState(() => _shownRows += _rows),
                            icon: const Icon(TablerIcons.chevronDown, size: 18),
                            label: Text(context.l10n.listMore),
                          ),
                        ),
                      ),
                    // a new task: the same card as a task, its text typed in place
                    if (!widget.showDone && !widget.flat)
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
        // the list's page: the same description and attachments as a task's page
        if (widget.page)
          DetailSections(
            // the add row leaves 8 below it; in the done tab the last task row leaves 4
            gapAbove: widget.showDone ? 12 : 8,
            desc: _meta.desc,
            onDesc: (d) => _setMeta(_meta.copyWith(desc: d.trim())),
            attachments: _meta.attachments,
            preview: _repo.preview,
            onOpen: _openAttachment,
            onRemove: _listUnattach,
            onAdd: _listAttach,
          ),
      ],
    );
  }
}

