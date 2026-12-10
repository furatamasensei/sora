import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../l10n/l10n.dart';
import '../../../todo/bloc/todo_lists_cubit.dart' show inboxList;
import '../../data/agenda_event.dart';

/// Daily list row for either an [AgendaEvent] or a dated [TodoItem]: a timeline row with the time on the left, a
/// coloured rail (events primary, to-dos tertiary) and the title on a rounded card.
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

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 52,
              child: Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      start,
                      maxLines: 2,
                      style: t.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700, color: item.isDone ? muted : null),
                    ),
                    if (end != null) Text(end, style: t.textTheme.labelSmall?.copyWith(color: muted)),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Material(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(18),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: todo ? (onToggleTodo ?? onTap) : onTap,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(width: 5, color: item.isDone ? rail.withValues(alpha: 0.35) : rail),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                item.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: t.textTheme.titleMedium?.copyWith(
                                  decoration: item.isDone ? TextDecoration.lineThrough : null,
                                  color: item.isDone ? muted : null,
                                ),
                              ),
                              if (detail.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Row(
                                  spacing: 4,
                                  children: [
                                    Icon(todo ? TablerIcons.checklist : TablerIcons.mapPin, size: 14, color: muted),
                                    Flexible(
                                      child: Text(
                                        detail,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: t.textTheme.bodySmall?.copyWith(color: muted),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      if (todo)
                        Center(
                          child: Checkbox(
                            shape: const CircleBorder(),
                            value: item.isDone,
                            onChanged: (_) => onToggleTodo?.call(),
                          ),
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.only(right: 12),
                          child: Icon(TablerIcons.chevronRight, size: 18, color: muted),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
