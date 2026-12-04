// What needs doing soon, from the stores already in memory: late first, then today, then what is coming. Opening
// the page marks it all read (the drawer's badge counts what is not).
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/readable.dart';
import '../../../l10n/l10n.dart';
import '../../agenda/data/agenda_repository.dart';
import '../../agenda/view/widgets/calendar_grid.dart' show agendaShortDateLabel, agendaTimeLabel;
import '../../finance/data/finance_repository.dart';
import '../../todo/data/todo_repository.dart';
import '../../search/view/item_links.dart';
import '../data/reminder.dart';
import '../data/reminder_store.dart';
import 'package:sora/core/widgets/edge_fade.dart';

class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key, this.clock, this.store = const ReminderStore()});

  /// "Now" for the page's grouping.
  final DateTime Function()? clock;
  final ReminderStore store;

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  late final _reminders = buildReminders(
    now: (widget.clock ?? DateTime.now)(),
    events: context.read<AgendaRepository>().snapshot ?? const {},
    todoLists: context.read<TodoRepository>().snapshot?.lists ?? const {},
    debts: context.read<FinanceRepository>().snapshot?.debts ?? const {},
  );
  late final DateTime _now = (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    // everything here has now been seen; ids that left the list are forgotten with them
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.store.markRead(_reminders.map((r) => r.id));
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: FadeAppBar(title: Text(l10n.notificationsTitle)),
      body: _reminders.isEmpty
          ? EmptyState(icon: TablerIcons.bellOff, title: l10n.notificationsEmptyTitle, body: l10n.notificationsEmptyBody)
          : Readable(
              child: ListView(
                padding: const EdgeInsets.only(bottom: 32),
                children: [
                  ..._section(ReminderBucket.overdue, l10n.notificationsOverdue, TablerIcons.alertTriangle),
                  ..._section(ReminderBucket.today, l10n.notificationsToday, TablerIcons.calendarEvent),
                  ..._section(ReminderBucket.upcoming, l10n.notificationsUpcoming, TablerIcons.clock),
                ],
              ),
            ),
    );
  }

  /// One date group's header and rows; nothing at all when the group is empty.
  List<Widget> _section(ReminderBucket bucket, String label, IconData icon) {
    final items = [for (final r in _reminders) if (r.bucketAt(_now) == bucket) r];
    if (items.isEmpty) return const [];
    final t = Theme.of(context);
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Row(
          spacing: 6,
          children: [
            Icon(icon, size: 16, color: t.colorScheme.onSurfaceVariant),
            Text(label, style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          ],
        ),
      ),
      for (final r in items) _ReminderRow(reminder: r),
    ];
  }
}

/// One reminder: the item, where it sits, when it is due, and the way there.
class _ReminderRow extends StatelessWidget {
  const _ReminderRow({required this.reminder});

  final Reminder reminder;

  static IconData _icon(ReminderKind kind) => switch (kind) {
    ReminderKind.agenda => TablerIcons.calendarEvent,
    ReminderKind.todo => TablerIcons.checklist,
    ReminderKind.debt => TablerIcons.wallet,
  };

  void _open(BuildContext context) {
    switch (reminder.kind) {
      case ReminderKind.agenda:
        openAgendaDay(context, reminder.at);
      case ReminderKind.todo:
        openTodoTask(context, list: reminder.list!, path: reminder.path);
      case ReminderKind.debt:
        openFinance(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final at = reminder.at;
    final timed = at.hour != 0 || at.minute != 0;
    final when = agendaShortDateLabel(context, at) + (timed ? ' · ${agendaTimeLabel(at.hour, at.minute)}' : '');
    return ListTile(
      leading: Icon(_icon(reminder.kind), size: 20, color: reminder.overdue ? t.colorScheme.error : null),
      title: Text(reminder.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [when, if (reminder.subtitle.isNotEmpty) reminder.subtitle].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
      ),
      onTap: () => _open(context),
    );
  }
}
