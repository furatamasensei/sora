import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../l10n/l10n.dart';
import '../../../meds/data/med_days.dart';
import '../../../todo/bloc/todo_lists_cubit.dart' show inboxList;
import '../../../todo/data/todo_item.dart';
import '../../../todo/view/widgets/chip_row.dart';
import '../../../todo/view/widgets/info_chip.dart';
import '../../../todo/view/widgets/marquee_text.dart';
import '../../../todo/view/widgets/todo_item_tile.dart';
import '../../../todo/view/widgets/tree_branch.dart';
import '../../data/agenda_event.dart';

/// A day's rows as a tree, like the To-do page: everything on the day hangs from the day's heading on the tree line;
/// a list's card carries its tasks one branch in, and a task its subtasks one more.
List<Widget> agendaRows(
  BuildContext context,
  List<AgendaDisplayItem> entries, {
  required void Function(String list, List<String> path) toggle,
  required void Function(AgendaEvent event) openEvent,
  required void Function(AgendaEvent event) toggleEvent,
}) {
  final top = <_Node>[];
  final lists = <String, List<AgendaDisplayItem>>{};
  for (final e in entries) {
    if (e.isDose) {
      // a medicine dose at its reminder time: read only, marked on the Obat page
      top.add(_Node(_DoseCard(dose: e.dose!)));
    } else if (!e.isTodo) {
      top.add(_Node(_EventCard(item: e, onTap: () => openEvent(e.event!), onToggle: () => toggleEvent(e.event!))));
    } else if (e.listName == null || e.listName!.isEmpty || e.listName == inboxList) {
      top.add(_taskNode(e, toggle));
    } else {
      (lists[e.listName!] ??= []).add(e);
    }
  }
  for (final MapEntry(key: name, value: tasks) in lists.entries) {
    top.add(_Node(_ListCard(name: name, tasks: [for (final t in tasks) t.item!]), [for (final t in tasks) _taskNode(t, toggle)]));
  }
  final rows = <Widget>[];
  _flatten(top, 0, const [], rows);
  return rows;
}

/// Cards on the day's tree line, one level, as the Agenda hangs its rows (the Obat page's doses).
List<Widget> treeRows(List<Widget> cards) {
  final rows = <Widget>[];
  _flatten([for (final c in cards) _Node(c)], 0, const [], rows);
  return rows;
}

/// A card and what hangs under it.
class _Node {
  _Node(this.card, [this.kids = const []]);
  final Widget card;
  final List<_Node> kids;
}

_Node _taskNode(AgendaDisplayItem e, void Function(String list, List<String> path) toggle) {
  final task = e.item!;
  final kids = task.children;
  final list = e.listName ?? '';
  return _Node(
    _tile(task, () => toggle(list, e.path!), progress: kids.isEmpty ? null : kids.where((c) => c.done).length / kids.length),
    [for (final kid in kids) _Node(_tile(kid, () => toggle(list, [...e.path!, kid.text])))],
  );
}

/// The To-do page's spacing: a level's line at 28 and its cards at 40, each level 24 further in.
double _lineX(int depth) => 28.0 + 24 * depth;

/// Each node becomes a row on its branch; the lines of the levels above that still have rows to come run on beside it.
void _flatten(List<_Node> nodes, int depth, List<double> trunks, List<Widget> rows) {
  for (final (i, n) in nodes.indexed) {
    final last = i == nodes.length - 1;
    final lineX = _lineX(depth);
    rows.add(
      _Trunks(
        xs: trunks,
        child: TreeBranch(
          first: i == 0,
          last: last,
          lineX: lineX,
          cardX: lineX + 12,
          child: Padding(padding: EdgeInsetsDirectional.fromSTEB(lineX + 12, 4, 16, 4), child: n.card),
        ),
      ),
    );
    _flatten(n.kids, depth + 1, last ? trunks : [...trunks, lineX], rows);
  }
}

/// Straight lines through a row at [xs]: the trunks of the levels above that go on below it.
class _Trunks extends StatelessWidget {
  const _Trunks({required this.xs, required this.child});
  final List<double> xs;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (xs.isEmpty) return child;
    final color = Theme.of(context).dividerColor;
    return Stack(
      children: [
        for (final x in xs) Positioned(left: x - 0.75, top: 0, bottom: 0, child: Container(width: 1.5, color: color)),
        child,
      ],
    );
  }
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
      margin: EdgeInsets.zero,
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

/// A medicine dose in the day's tree: its name, its amount and the time its reminder rings. Read only here (the Obat
/// page is where a dose is marked), so its box only shows whether it was taken.
class _DoseCard extends StatelessWidget {
  const _DoseCard({required this.dose});
  final Dose dose;

  @override
  Widget build(BuildContext context) {
    final med = dose.medicine;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsetsDirectional.only(start: 1, end: 16),
        horizontalTitleGap: 1,
        leading: Checkbox(shape: const CircleBorder(), value: dose.taken, onChanged: null),
        title: MarqueeText(med.name),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 2),
          child: ChipRow(
            children: [
              InfoChip(icon: TablerIcons.pill, text: medDoseLabel(context.l10n, med.amount, med.unit)),
              InfoChip(icon: TablerIcons.clock, text: dose.slot.time),
            ],
          ),
        ),
      ),
    );
  }
}

/// An event in the To-do card's look: the same round box, its time and place as chips.
class _EventCard extends StatelessWidget {
  const _EventCard({required this.item, required this.onTap, required this.onToggle});
  final AgendaDisplayItem item;
  final VoidCallback onTap, onToggle;

  @override
  Widget build(BuildContext context) {
    final ev = item.event!;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsetsDirectional.only(start: 1, end: 16),
        horizontalTitleGap: 1,
        // the To-do card's round box: checks the event off (Sora-only); a tap on the card opens it
        leading: Checkbox(shape: const CircleBorder(), value: ev.done, onChanged: (_) => onToggle()),
        // struck through and dimmed when checked off, like a done task
        title: MarqueeText(
          ev.title,
          style: ev.done
              ? TextStyle(
                  decoration: TextDecoration.lineThrough,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                )
              : null,
        ),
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
