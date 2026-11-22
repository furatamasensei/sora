import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/load_status.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/readable.dart';
import '../../calendar/data/calendar_repository.dart';
import '../bloc/todo_list_cubit.dart';
import '../bloc/todo_lists_cubit.dart';
import '../data/todo_repository.dart';
import 'widgets/add_task_card.dart';
import 'todo_task_page.dart';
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
              if (s.status == LoadStatus.failed) const ListTile(title: Text('Tidak bisa memuat dari server. Tarik ke bawah untuk mencoba lagi.')),
              if (s.status == LoadStatus.ready && !s.hasAny(done: done))
                done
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

