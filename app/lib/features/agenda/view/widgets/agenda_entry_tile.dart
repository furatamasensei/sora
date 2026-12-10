import 'package:material_ui/material_ui.dart';

import '../../../../l10n/l10n.dart';
import '../../../todo/bloc/todo_lists_cubit.dart' show inboxList;
import '../../data/agenda_event.dart';

/// Daily list row for either an [AgendaEvent] or a dated [TodoItem]: the time on the left, a small dot (events
/// primary, to-dos tertiary) and the title, on the page itself.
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
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final l10n = context.l10n;
    final muted = scheme.onSurfaceVariant;
    final todo = item.isTodo;
    final rail = todo ? scheme.tertiary : scheme.primary;

    // "09:00 - 10:00" splits into a bold start and a muted end; all-day and to-dos keep one line
    final label = item.allDay ? l10n.agendaAllDay : item.timeLabel;
    final parts = label.split(RegExp(r'\s*[-–]\s*'));
    final start = parts.first;
    final end = parts.length > 1 ? parts[1] : null;

    final String detail;
    if (todo) {
      final raw = item.listName ?? '';
      detail = raw == inboxList || raw.isEmpty ? l10n.agendaMainTodoList : raw;
    } else {
      detail = item.event!.location;
    }

    return InkWell(
      onTap: todo ? (onToggleTodo ?? onTap) : onTap,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 10, todo ? 8 : 20, 10),
        child: Row(
          children: [
            SizedBox(
              width: 48,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(start, maxLines: 2, style: t.textTheme.labelLarge?.copyWith(color: muted)),
                  if (end != null) Text(end, style: t.textTheme.labelSmall?.copyWith(color: muted)),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: item.isDone ? rail.withValues(alpha: 0.35) : rail, shape: BoxShape.circle),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: t.textTheme.bodyLarge?.copyWith(
                      decoration: item.isDone ? TextDecoration.lineThrough : null,
                      color: item.isDone ? muted : null,
                    ),
                  ),
                  if (detail.isNotEmpty)
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                ],
              ),
            ),
            if (todo)
              Checkbox(
                shape: const CircleBorder(),
                value: item.isDone,
                onChanged: (_) => onToggleTodo?.call(),
              ),
          ],
        ),
      ),
    );
  }
}
