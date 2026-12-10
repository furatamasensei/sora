import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../l10n/l10n.dart';
import '../../../todo/data/todo_item.dart';
import '../../../todo/view/widgets/chip_row.dart';
import '../../../todo/view/widgets/info_chip.dart';
import '../../../todo/view/widgets/marquee_text.dart';
import '../../../todo/view/widgets/todo_item_tile.dart';
import '../../../todo/view/widgets/tree_branch.dart';
import '../../data/agenda_event.dart';

/// Daily list row for either an [AgendaEvent] or a dated [TodoItem], in the To-do page's card: a dated task is the
/// To-do card itself with its subtasks hung under it on the tree line; an event is the same card with its icon where
/// the check box sits and its time and place as chips.
class AgendaEntryTile extends StatelessWidget {
  const AgendaEntryTile({
    super.key,
    required this.item,
    required this.onTap,
    this.onToggleTodo,
    this.onToggleChild,
  });

  final AgendaDisplayItem item;
  final VoidCallback onTap;
  final VoidCallback? onToggleTodo;

  /// A subtask's check box, by its full path in the list.
  final ValueChanged<List<String>>? onToggleChild;

  static const _row = EdgeInsetsDirectional.fromSTEB(16, 4, 16, 4);

  @override
  Widget build(BuildContext context) {
    if (!item.isTodo) return Padding(padding: _row, child: _EventCard(item: item, onTap: onTap));

    final task = item.item!;
    final kids = task.children;
    Widget tile(TodoItem it, VoidCallback toggle, {double? progress}) => TodoItemTile(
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: _row,
          child: tile(
            task,
            onToggleTodo ?? onTap,
            progress: kids.isEmpty ? null : kids.where((c) => c.done).length / kids.length,
          ),
        ),
        for (final (i, kid) in kids.indexed)
          TreeBranch(
            first: i == 0,
            last: i == kids.length - 1,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(40, 4, 16, 4),
              child: tile(kid, () => onToggleChild?.call([...item.path!, kid.text])),
            ),
          ),
      ],
    );
  }
}

/// An event in the To-do card's look.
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
        // the To-do card's insets: the icon where its check box sits, 16 between it and the text
        contentPadding: const EdgeInsetsDirectional.only(start: 1, end: 16),
        horizontalTitleGap: 1,
        leading: SizedBox(
          width: 48,
          child: Icon(TablerIcons.calendarEvent, size: 20, color: Theme.of(context).colorScheme.primary),
        ),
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
