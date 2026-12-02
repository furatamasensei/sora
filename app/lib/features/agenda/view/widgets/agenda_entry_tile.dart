import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../l10n/l10n.dart';
import '../../../todo/bloc/todo_lists_cubit.dart' show inboxList;
import '../../../todo/view/widgets/info_chip.dart';
import '../../data/agenda_event.dart';

/// Daily list row for either an [AgendaEvent] or a dated [TodoItem].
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
    final timeText = item.allDay ? context.l10n.agendaAllDay : item.timeLabel;

    final syncBadge = item.isSyncedToGoogle
        ? Tooltip(
            message: context.l10n.agendaSynced,
            child: Icon(TablerIcons.brandGoogle, size: 15, color: scheme.primary),
          )
        : null;

    if (item.isTodo) {
      final rawList = item.listName ?? '';
      final listLabel = rawList == inboxList || rawList.isEmpty ? context.l10n.agendaMainTodoList : rawList;
      return Card(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          contentPadding: const EdgeInsetsDirectional.only(start: 4, end: 12),
          horizontalTitleGap: 4,
          leading: Checkbox(
            shape: const CircleBorder(),
            value: item.isDone,
            onChanged: (_) => onToggleTodo?.call(),
          ),
          title: Text(
            item.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: item.isDone
                ? t.textTheme.bodyLarge?.copyWith(
                    decoration: TextDecoration.lineThrough,
                    color: scheme.onSurfaceVariant,
                  )
                : t.textTheme.bodyLarge,
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  timeText,
                  style: t.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
                InfoChip(icon: TablerIcons.checklist, text: listLabel),
              ],
            ),
          ),
          trailing: syncBadge,
          onTap: onToggleTodo ?? onTap,
        ),
      );
    }

    final ev = item.event!;
    final subtitleText = ev.location.isEmpty ? timeText : '$timeText · ${ev.location}';

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsetsDirectional.only(start: 16, end: 12),
        leading: Container(
          width: 4,
          height: 36,
          decoration: BoxDecoration(
            color: scheme.primary,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        title: Text(ev.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
            subtitleText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
        trailing: syncBadge,
        onTap: onTap,
      ),
    );
  }
}
