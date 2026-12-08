import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/layout/adaptive_sheet.dart';
import '../../../core/layout/window_size.dart';
import '../../../core/load_status.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/readable.dart';
import '../../../l10n/l10n.dart';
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
import 'package:sora/core/widgets/edge_fade.dart';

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
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: FadeAppBar(
        title: Text(l10n.todoTitle),
        actions: [
          // on: the icon fills in the primary colour and a badge counts the filters
          BlocSelector<TodoListsCubit, TodoListsState, int>(
            selector: (s) => s.filter.count,
            builder: (context, n) => IconButton(
              tooltip: n > 0 ? l10n.todoFilterActive : l10n.todoFilter,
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
          tabs: [
            Tab(text: l10n.todoTabOpen),
            Tab(text: l10n.todoTabDone),
          ],
        ),
      ),
      body: BlocBuilder<TodoListsCubit, TodoListsState>(
        builder: (context, s) => TabBarView(controller: _tabs, children: [_tab(context, s, done: false), _tab(context, s, done: true)]),
      ),
    );
  }

  Future<void> _showFilter(BuildContext context) {
    final cubit = context.read<TodoListsCubit>();
    return showAdaptiveSheet<void>(
      context,
      builder: (_) => BlocProvider.value(value: cubit, child: const _FilterSheet()),
    );
  }

  /// One tab: the lists that are (not) fully done, in the arranged order (the others folded away); each list's handle drags it.
  Widget _tab(BuildContext context, TodoListsState s, {required bool done}) {
    final cubit = context.read<TodoListsCubit>();
    final l10n = context.l10n;
    // every list is in both tabs: each card folds itself in or out of a tab (animated) as it becomes (un)done
    final lists = s.visible;
    final header = Column(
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
        if (s.status == LoadStatus.failed) ListTile(title: Text(l10n.todoLoadFailed)),
        if (s.status == LoadStatus.ready && !s.hasAny(done: done))
          s.filter.isActive
              ? EmptyState(
                  icon: TablerIcons.filterOff,
                  title: l10n.todoFilterEmptyTitle,
                  body: l10n.todoFilterEmptyBody,
                )
              : done
              ? EmptyState(
                  icon: TablerIcons.circleCheck,
                  title: l10n.todoDoneEmptyTitle,
                  body: l10n.todoDoneEmptyBody,
                )
              : EmptyState(
                  icon: TablerIcons.checklist,
                  title: l10n.todoOpenEmptyTitle,
                  body: l10n.todoOpenEmptyBody,
                ),
      ],
    );
    final footer = done
        ? null
        : AddTaskCard(
            tags: s.tags,
            hint: l10n.todoNewListHint,
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            onSubmit: (text, due, withTime, tags) => cubit.create(text.toLowerCase(), due: due, withTime: withTime, tags: tags),
          );
    // a computer's window lays the lists out in columns (dragging is a phone gesture); a phone keeps one column
    final expanded = WindowSize.of(context) == WindowSize.expanded;
    final cards = [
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
          showHandle: !expanded,
          onChanged: (items) => cubit.changed(e.key, items),
          onToggle: () => cubit.toggle(e.key),
          onDeleted: cubit.load,
        ),
    ];

    return RefreshIndicator(
      onRefresh: () => cubit.load(force: true),
      child: expanded
          ? LayoutBuilder(
              builder: (context, box) {
                // the cards share the width left inside the page's 16 margins
                final columns = box.maxWidth >= 1400 ? 3 : 2;
                final width = (box.maxWidth - 32 - 12 * (columns - 1)) / columns;
                final rows = (cards.length + columns - 1) ~/ columns;
                // a row of cards at a time: a long list of lists builds only what is on screen
                return ListView.builder(
                  padding: const EdgeInsets.only(top: 12, bottom: 96),
                  itemCount: rows + 2,
                  itemBuilder: (context, i) {
                    if (i == 0) return header;
                    if (i > rows) return footer ?? const SizedBox.shrink();
                    final from = (i - 1) * columns;
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var col = 0; col < columns; col++) ...[
                            if (col > 0) const SizedBox(width: 12),
                            SizedBox(
                              width: width,
                              child: from + col < cards.length ? cards[from + col] : const SizedBox.shrink(),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                );
              },
            )
          : Readable(
              child: ReorderableListView.builder(
                // 12 + the card's 4 margin = 16 below the tab bar, like the 16 at the sides
                padding: const EdgeInsets.only(top: 12, bottom: 96),
                buildDefaultDragHandles: false,
                onReorderItem: (from, to) => cubit.reorder([for (final e in lists) e.key], from, to),
                // the one row for a new parent list, below every card
                footer: footer,
                header: header,
                itemCount: cards.length,
                itemBuilder: (context, i) => cards[i],
              ),
            ),
    );
  }
}

/// The overview's filter: tags, deadline and maker as chips; each tap applies at once.
class _FilterSheet extends StatelessWidget {
  const _FilterSheet();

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
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final due = <(Due, IconData, String)>[
      (Due.overdue, TablerIcons.alertTriangle, l10n.todoOverdue),
      (Due.today, TablerIcons.calendarEvent, l10n.todoToday),
      (Due.week, TablerIcons.calendarWeek, l10n.todoNextWeek),
    ];
    final by = <(By, String)>[(By.me, l10n.todoByMe), (By.sora, l10n.todoBySora)];
    return BlocBuilder<TodoListsCubit, TodoListsState>(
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
                section(l10n.todoTag, [
                  for (final t in s.tags.keys)
                    _option(
                      context,
                      selected: f.tags.contains(t),
                      onTap: () => cubit.setFilter(f.copyWith(tags: f.tags.contains(t) ? ({...f.tags}..remove(t)) : {...f.tags, t})),
                      label: t,
                      avatar: CircleAvatar(backgroundColor: tagColor(s.tags[t]), radius: 5),
                    ),
                ]),
              section(l10n.todoDue, [
                for (final (value, icon, label) in due)
                  _option(
                    context,
                    selected: f.due == value,
                    onTap: () => cubit.setFilter(f.copyWith(due: f.due == value ? Due.any : value)),
                    label: label,
                    avatar: Icon(icon, size: 16),
                  ),
              ]),
              section(l10n.todoFilterBy, [
                for (final (value, label) in by)
                  _option(
                    context,
                    selected: f.by == value,
                    onTap: () => cubit.setFilter(f.copyWith(by: f.by == value ? By.any : value)),
                    label: label,
                    avatar: CreatorAvatar(sora: value == By.sora, size: 18),
                  ),
              ]),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(onPressed: f.isActive ? () => cubit.setFilter(const TodoFilter()) : null, child: Text(l10n.todoReset)),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
