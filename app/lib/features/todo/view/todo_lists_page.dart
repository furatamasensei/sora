import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/load_status.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/readable.dart';
import '../../calendar/data/calendar_repository.dart';
import '../bloc/todo_list_cubit.dart';
import '../bloc/todo_lists_cubit.dart';
import '../data/todo_filter.dart';
import '../data/todo_repository.dart';
import 'widgets/add_task_card.dart';
import 'todo_task_page.dart';
import 'widgets/creator_chip.dart';
import 'widgets/tag_chip.dart';
import 'widgets/todo_list_card.dart';

/// All to-do lists, each a card that expands to its items.
class TodoListsPage extends StatelessWidget {
  const TodoListsPage({super.key});

  @override
  Widget build(BuildContext context) =>
      BlocProvider(create: (ctx) => TodoListsCubit(ctx.read<TodoRepository>())..load(), child: const _TodoListsView());
}

/// Builds the to-do page, a list's page and a task's page once, offstage, as soon as the data is in memory, then drops
/// them: the first real open is then as quick as a later one (in a debug build a page's code is compiled on its first
/// build: ~0.8 s measured for the overview, ~0.1 s for a task page; fonts and icons load then too). No network: the
/// warm-up cubits are never loaded.
class TodoWarmup extends StatefulWidget {
  const TodoWarmup({super.key});

  @override
  State<TodoWarmup> createState() => _TodoWarmupState();
}

class _TodoWarmupState extends State<TodoWarmup> {
  bool _build = false, _done = false;

  @override
  void initState() {
    super.initState();
    context.read<TodoRepository>().warm.then((_) {
      if (mounted) setState(() => _build = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_build || _done) return const SizedBox.shrink();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _done = true);
    });
    return Offstage(
      child: TickerMode(
        enabled: false,
        child: BlocProvider(
          create: (ctx) => TodoListsCubit(ctx.read<TodoRepository>()),
          child: Stack(children: [const _TodoListsView(), _detailPages(context)]),
        ),
      ),
    );
  }

  /// A list's page and a task's page, from the first list in memory (none: nothing to warm).
  Widget _detailPages(BuildContext context) {
    final repo = context.read<TodoRepository>();
    final snap = repo.snapshot;
    final first = snap?.lists.entries.where((e) => e.value.isNotEmpty).firstOrNull;
    if (snap == null || first == null) return const SizedBox.shrink();
    Future<void> none(_, _) async {}
    final actions = TodoTaskActions(
      toggle: none,
      pickDue: none,
      pickDate: none,
      pickTime: none,
      tags: none,
      remove: none,
      clearDue: (_) async {},
      attach: (_) async {},
      openAttachment: (_) async {},
      removeAttachment: none,
      preview: (_) async => null,
    );
    return BlocProvider(
      // never loaded: no network
      create: (ctx) => TodoListCubit(repo: repo, calendar: ctx.read<CalendarRepository>(), name: first.key, items: first.value),
      child: Builder(
        builder: (ctx) {
          final cubit = ctx.read<TodoListCubit>();
          return Stack(
            children: [
              TodoListCard(
                index: 0,
                name: first.key,
                items: first.value,
                page: true,
                cubit: cubit,
                tags: snap.tags,
                meta: snap.meta[first.key],
                onToggle: () {},
                onChanged: (_) {},
                onDeleted: () {},
              ),
              TodoTaskPage(args: (cubit: cubit, path: [first.value.first.text], tags: snap.tags, actions: actions)),
            ],
          );
        },
      ),
    );
  }
}

class _TodoListsView extends StatefulWidget {
  const _TodoListsView();

  @override
  State<_TodoListsView> createState() => _TodoListsViewState();
}

class _TodoListsViewState extends State<_TodoListsView> with SingleTickerProviderStateMixin {
  /// The tabs: lists with something open, then fully done ones. Swiping or tapping switches.
  late final _tabs = TabController(length: 2, vsync: this)..addListener(() => setState(() {}));


  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('To-do'),
      actions: [
        // on: the icon fills in the primary colour and a badge counts the filters
        BlocSelector<TodoListsCubit, TodoListsState, int>(
          selector: (s) => s.filter.count,
          builder: (context, n) => IconButton(
            tooltip: n > 0 ? 'Filter (aktif)' : 'Filter',
            icon: Badge.count(
              count: n,
              isLabelVisible: n > 0,
              child: Icon(n > 0 ? TablerIcons.filterFilled : TablerIcons.filter, size: 20),
            ),
            color: n > 0 ? Theme.of(context).colorScheme.primary : null,
            onPressed: () => _showFilter(context),
          ),
        ),
      ],
      bottom: TabBar(
        controller: _tabs,
        tabs: const [
          Tab(text: 'Belum selesai'),
          Tab(text: 'Selesai'),
        ],
      ),
    ),
    body: BlocBuilder<TodoListsCubit, TodoListsState>(
      builder: (context, s) => TabBarView(controller: _tabs, children: [_tab(context, s, done: false), _tab(context, s, done: true)]),
    ),
  );

  Future<void> _showFilter(BuildContext context) {
    final cubit = context.read<TodoListsCubit>();
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => BlocProvider.value(value: cubit, child: const _FilterSheet()),
    );
  }

  /// One tab: the lists that are (not) fully done, in the arranged order (the others folded away); each list's handle drags it.
  Widget _tab(BuildContext context, TodoListsState s, {required bool done}) {
    final cubit = context.read<TodoListsCubit>();
    // every list is in both tabs: each card folds itself in or out of a tab (animated) as it becomes (un)done
    final lists = s.visible;
    return RefreshIndicator(
      onRefresh: cubit.load,
      child: Readable(
        child: ReorderableListView(
          // 12 + the card's 4 margin = 16 below the tab bar, like the 16 at the sides
          padding: const EdgeInsets.only(top: 12, bottom: 96),
          buildDefaultDragHandles: false,
          onReorderItem: (from, to) => cubit.reorder([for (final e in lists) e.key], from, to),
          // the one row for a new parent list, below every card
          footer: done
              ? null
              : AddTaskCard(
                  tags: s.tags,
                  hint: 'Daftar baru…',
                  margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  onSubmit: (text, due, withTime, tags) =>
                      cubit.create(text.toLowerCase(), due: due, withTime: withTime, tags: tags),
                ),
          header: Column(
            children: [
              // the main to-do: its tasks as top-level cards (not a list), above the lists
              if (s.inbox.isNotEmpty)
                TodoListCard(
                  key: const ValueKey(inboxList),
                  index: 0,
                  name: inboxList,
                  items: s.inbox,
                  tags: s.tags,
                  filter: s.filter,
                  showDone: done,
                  flat: true,
                  onChanged: (items) => cubit.changed(inboxList, items),
                  onToggle: () {},
                  onDeleted: cubit.load,
                ),
              if (s.status == LoadStatus.failed) const ListTile(title: Text('Tidak bisa memuat dari server. Tarik ke bawah untuk mencoba lagi.')),
              if (s.status == LoadStatus.ready && !s.hasAny(done: done))
                s.filter.isActive
                    ? const EmptyState(
                        icon: TablerIcons.filterOff,
                        title: 'Tidak ada yang cocok dengan filter',
                        body: 'Ubah atau reset filter di kanan atas.',
                      )
                    : done
                    ? const EmptyState(
                        icon: TablerIcons.circleCheck,
                        title: 'Belum ada yang selesai',
                        body: 'Daftar yang semua tugasnya sudah dicentang muncul di sini.',
                      )
                    : const EmptyState(
                        icon: TablerIcons.checklist,
                        title: 'Tidak ada tugas tertunda',
                        body: 'Minta Sora: "tambah susu ke daftar belanja".',
                      ),
            ],
          ),
          children: [
            for (final (i, e) in lists.indexed)
              TodoListCard(
                key: ValueKey(e.key),
                index: i,
                name: e.key,
                items: e.value,
                tags: s.tags,
                meta: s.meta[e.key],
                expanded: e.key == s.open,
                filter: s.filter,
                showDone: done,
                onChanged: (items) => cubit.changed(e.key, items),
                onToggle: () => cubit.toggle(e.key),
                onDeleted: cubit.load,
              ),
          ],
        ),
      ),
    );
  }
}

/// The overview's filter: tags, deadline and maker as chips; each tap applies at once.
class _FilterSheet extends StatelessWidget {
  const _FilterSheet();

  static const _due = {
    Due.overdue: (TablerIcons.alertTriangle, 'Terlambat'),
    Due.today: (TablerIcons.calendarEvent, 'Hari ini'),
    Due.week: (TablerIcons.calendarWeek, '7 hari ke depan'),
  };
  static const _by = {By.me: 'Saya', By.sora: 'Sora'};

  /// A filter option: Material's chip at its default size, in the to-do chips' look (a pill without a border, one
  /// fill for every option; a tag shows its colour only as the dot). A tap toggles it.
  static Widget _option(
    BuildContext context, {
    required bool selected,
    required VoidCallback onTap,
    required String label,
    required Widget avatar,
  }) {
    return FilterChip(label: Text(label), avatar: avatar, selected: selected, onSelected: (_) => onTap());
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<TodoListsCubit, TodoListsState>(
    builder: (context, s) {
      final cubit = context.read<TodoListsCubit>();
      final f = s.filter;
      final text = Theme.of(context).textTheme;
      Widget section(String title, List<Widget> chips) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: text.labelMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: chips),
          ],
        ),
      );
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (s.tags.isNotEmpty)
              section('Tag', [
                for (final t in s.tags.keys)
                  _option(
                    context,
                    selected: f.tags.contains(t),
                    onTap: () => cubit.setFilter(f.copyWith(tags: f.tags.contains(t) ? ({...f.tags}..remove(t)) : {...f.tags, t})),
                    label: t,
                    avatar: CircleAvatar(backgroundColor: tagColor(s.tags[t]), radius: 5),
                  ),
              ]),
            section('Tenggat', [
              for (final e in _due.entries)
                _option(
                  context,
                  selected: f.due == e.key,
                  onTap: () => cubit.setFilter(f.copyWith(due: f.due == e.key ? Due.any : e.key)),
                  label: e.value.$2,
                  avatar: Icon(e.value.$1, size: 16),
                ),
            ]),
            section('Dibuat oleh', [
              for (final e in _by.entries)
                _option(
                  context,
                  selected: f.by == e.key,
                  onTap: () => cubit.setFilter(f.copyWith(by: f.by == e.key ? By.any : e.key)),
                  label: e.value,
                  avatar: CreatorAvatar(sora: e.key == By.sora, size: 18),
                ),
            ]),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Align(
                alignment: Alignment.centerRight,
                child: TextButton(onPressed: f.isActive ? () => cubit.setFilter(const TodoFilter()) : null, child: const Text('Reset')),
              ),
            ),
          ],
        ),
      );
    },
  );
}
