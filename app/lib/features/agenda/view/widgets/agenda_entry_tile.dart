import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../l10n/l10n.dart';
import '../../../todo/bloc/todo_lists_cubit.dart' show inboxList;
import '../../../todo/data/todo_item.dart';
import '../../../todo/view/widgets/chip_row.dart';
import '../../../todo/view/widgets/info_chip.dart';
import '../../../todo/view/widgets/marquee_text.dart';
import '../../../todo/view/widgets/todo_item_tile.dart';
import '../../../todo/view/widgets/tree_branch.dart';
import '../../data/agenda_event.dart';

/// A day's rows laid out like the To-do page: events and the main to-do's tasks as cards of their own, every other
/// list as its card with its tasks hung under it on the tree line, and each task's subtasks one branch further in.
List<Widget> agendaRows(
  BuildContext context,
  List<AgendaDisplayItem> entries, {
  required void Function(String list, List<String> path) toggle,
  required void Function(AgendaEvent event) openEvent,
}) {
  final rows = <Widget>[];
  final lists = <String, List<AgendaDisplayItem>>{};
  for (final e in entries) {
    if (!e.isTodo) {
      rows.add(Padding(padding: _top, child: _EventCard(item: e, onTap: () => openEvent(e.event!))));
    } else if (e.listName == null || e.listName!.isEmpty || e.listName == inboxList) {
      rows.addAll(_task(e, toggle, under: false, first: false, last: false));
    } else {
      (lists[e.listName!] ??= []).add(e);
    }
  }
  for (final MapEntry(key: name, value: tasks) in lists.entries) {
    rows.add(_ListCard(name: name, tasks: [for (final t in tasks) t.item!]));
    for (final (i, t) in tasks.indexed) {
      rows.addAll(_task(t, toggle, under: true, first: i == 0, last: i == tasks.length - 1));
    }
  }
  return rows;
}

const _top = EdgeInsetsDirectional.fromSTEB(16, 4, 16, 4);

/// A task's card and its subtasks: at the top level (16) or under its list's trunk (line 28, card 40); its subtasks
/// hang 12 further in, with the list's trunk running on beside them while more tasks follow.
List<Widget> _task(
  AgendaDisplayItem e,
  void Function(String list, List<String> path) toggle, {
  required bool under,
  required bool first,
  required bool last,
}) {
  final task = e.item!;
  final kids = task.children;
  final list = e.listName ?? '';
  final card = _tile(
    task,
    () => toggle(list, e.path!),
    progress: kids.isEmpty ? null : kids.where((c) => c.done).length / kids.length,
  );
  final lineX = under ? 52.0 : 28.0;
  final indent = under ? 64.0 : 40.0;
  final subs = Column(
    children: [
      for (final (i, kid) in kids.indexed)
        TreeBranch(
          first: i == 0,
          last: i == kids.length - 1,
          lineX: lineX,
          cardX: indent,
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(indent, 4, 16, 4),
            child: _tile(kid, () => toggle(list, [...e.path!, kid.text])),
          ),
        ),
    ],
  );
  return [
    if (under)
      TreeBranch(first: first, last: last, child: Padding(padding: const EdgeInsetsDirectional.fromSTEB(40, 4, 16, 4), child: card))
    else
      Padding(padding: _top, child: card),
    if (kids.isNotEmpty)
      under && !last
          ? Builder(
              builder: (context) => Stack(
                children: [
                  Positioned(left: 28 - 0.75, top: 0, bottom: 0, child: Container(width: 1.5, color: Theme.of(context).dividerColor)),
                  subs,
                ],
              ),
            )
          : subs,
  ];
}

Widget _tile(TodoItem it, VoidCallback toggle, {double? progress}) => TodoItemTile(
  item: it,
  index: 0,
  editing: false,
  showHandle: false,
  progress: progress,
  onToggle: toggle,
  onTap: toggle,
  // no in-place rename here: the task's own list is where it is edited
  onLongPress: () {},
  onEditMode: () {},
  onRename: (_) {},
);

/// A list's card as the To-do page draws it: its check box (every shown task done), its name and a progress ring.
class _ListCard extends StatelessWidget {
  const _ListCard({required this.name, required this.tasks});
  final String name;
  final List<TodoItem> tasks;

  @override
  Widget build(BuildContext context) {
    final done = tasks.where((t) => t.done).length;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsetsDirectional.only(start: 1, end: 16),
        horizontalTitleGap: 1,
        leading: Checkbox(shape: const CircleBorder(), value: tasks.isNotEmpty && done == tasks.length, onChanged: null),
        title: MarqueeText(name),
        trailing: SizedBox.square(
          dimension: 18,
          child: CircularProgressIndicator(
            value: tasks.isEmpty ? 0 : done / tasks.length,
            strokeWidth: 3,
            strokeCap: StrokeCap.round,
            backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
          ),
        ),
      ),
    );
  }
}

/// An event in the To-do card's look: the same round box, its time and place as chips.
class _EventCard extends StatelessWidget {
  const _EventCard({required this.item, required this.onTap});
  final AgendaDisplayItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ev = item.event!;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsetsDirectional.only(start: 1, end: 16),
        horizontalTitleGap: 1,
        // the To-do card's round box, so an event reads as the same card; an event is not checked off, a tap opens it
        leading: Checkbox(shape: const CircleBorder(), value: false, onChanged: (_) => onTap()),
        title: MarqueeText(ev.title),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 2),
          child: ChipRow(
            children: [
              InfoChip(icon: TablerIcons.clock, text: item.allDay ? context.l10n.agendaAllDay : item.timeLabel),
              if (ev.location.isNotEmpty) InfoChip(icon: TablerIcons.mapPin, text: ev.location),
            ],
          ),
        ),
        onTap: onTap,
      ),
    );
  }
}
