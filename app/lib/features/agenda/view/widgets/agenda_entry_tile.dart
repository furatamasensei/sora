import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../l10n/l10n.dart';
import '../../../todo/bloc/todo_lists_cubit.dart' show inboxList;
import '../../../todo/view/widgets/chip_row.dart';
import '../../../todo/view/widgets/info_chip.dart';
import '../../../todo/view/widgets/marquee_text.dart';
import '../../data/agenda_event.dart';

/// Daily list row for either an [AgendaEvent] or a dated [TodoItem], in the To-do page's card look: a round check box
/// (or the event's icon in its place), the title, and the time, place or list as chips under it.
class AgendaEntryTile extends StatelessWidget {
  const AgendaEntryTile({
    super.key,
    required this.item,
    required this.onTap,
    this.onToggleTodo,
  });

  final AgendaDisplayItem item;
  final VoidCallback onTap;
  final VoidCallback? onToggleTodo;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final time = InfoChip(icon: TablerIcons.clock, text: item.allDay ? l10n.agendaAllDay : item.timeLabel);
    final todo = item.isTodo;
    final raw = item.listName ?? '';

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        // the To-do card's insets: the check box at start 1, 16 between it and the text
        contentPadding: const EdgeInsetsDirectional.only(start: 1, end: 16),
        horizontalTitleGap: 1,
        leading: todo
            ? Checkbox(
                shape: const CircleBorder(),
                value: item.isDone,
                onChanged: (_) => onToggleTodo?.call(),
              )
            : SizedBox(
                width: 48,
                child: Icon(TablerIcons.calendarEvent, size: 20, color: scheme.primary),
              ),
        title: MarqueeText(item.title, style: item.isDone ? const TextStyle(decoration: TextDecoration.lineThrough) : null),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 2),
          child: ChipRow(
            children: [
              time,
              if (todo) InfoChip(icon: TablerIcons.checklist, text: raw == inboxList || raw.isEmpty ? l10n.agendaMainTodoList : raw),
              if (!todo && item.event!.location.isNotEmpty) InfoChip(icon: TablerIcons.mapPin, text: item.event!.location),
            ],
          ),
        ),
        onTap: todo ? (onToggleTodo ?? onTap) : onTap,
      ),
    );
  }
}
