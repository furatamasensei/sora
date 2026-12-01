import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/load_status.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/keyboard_inset.dart';
import '../../../core/widgets/readable.dart';
import '../../calendar/data/calendar_repository.dart';
import '../../todo/data/todo_repository.dart';
import '../bloc/agenda_cubit.dart';
import '../data/agenda_repository.dart';
import 'widgets/agenda_entry_tile.dart';
import 'widgets/calendar_grid.dart';
import 'widgets/event_sheet.dart';

/// Unified built-in schedule screen showing monthly/weekly calendar and daily events + dated to-dos.
class AgendaPage extends StatelessWidget {
  const AgendaPage({super.key, this.clock});

  final DateTime Function()? clock;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (ctx) => AgendaCubit(
      agenda: ctx.read<AgendaRepository>(),
      todo: ctx.read<TodoRepository>(),
      calendar: ctx.read<CalendarRepository>(),
      clock: clock,
    )..load(),
    child: _AgendaView(clock: clock ?? DateTime.now),
  );
}

class _AgendaView extends StatelessWidget {
  const _AgendaView({required this.clock});

  final DateTime Function() clock;

  bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final cubit = context.read<AgendaCubit>();

    return BlocConsumer<AgendaCubit, AgendaState>(
      listenWhen: (a, b) => b.messageId != a.messageId && b.message != null,
      listener: (context, s) => ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(s.message!))),
      builder: (context, s) {
        final now = clock();
        final today = DateTime(now.year, now.month, now.day);
        final showTodayBtn = !_sameDay(s.selectedDate, today);
        final entries = s.entriesFor(s.selectedDate);

        return IgnoreKeyboard(
          child: Scaffold(
            appBar: AppBar(
              title: const Text('Agenda'),
              actions: [
                if (showTodayBtn)
                  TextButton(
                    onPressed: cubit.jumpToday,
                    child: const Text('Hari ini'),
                  ),
                IconButton(
                  tooltip: s.view == AgendaCalendarView.month ? 'Tampilan minggu' : 'Tampilan bulan',
                  icon: Icon(
                    s.view == AgendaCalendarView.month ? TablerIcons.calendarWeek : TablerIcons.calendarMonth,
                    size: 20,
                  ),
                  onPressed: cubit.toggleView,
                ),
                IconButton(
                  tooltip: s.connected ? 'Sinkronkan Google Calendar' : 'Hubungkan Google Calendar',
                  onPressed: s.syncing ? null : (s.connected ? cubit.syncNow : cubit.connectGoogle),
                  icon: s.syncing
                      ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : Icon(
                          TablerIcons.refresh,
                          size: 20,
                          color: s.connected ? null : scheme.onSurfaceVariant,
                        ),
                ),
              ],
            ),
            floatingActionButton: FloatingActionButton(
              tooltip: 'Tambah agenda',
              onPressed: () => openEventSheet(context, cubit, initialDate: s.selectedDate),
              child: const Icon(TablerIcons.plus),
            ),
            body: s.status == LoadStatus.loading && s.events.isEmpty && s.todos.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: cubit.load,
                    child: Readable(
                      child: CustomScrollView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        slivers: [
                          SliverToBoxAdapter(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (!s.connected) _ConnectBanner(onConnect: cubit.connectGoogle),
                                CalendarGrid(
                                  focusedDate: s.focusedDate,
                                  selectedDate: s.selectedDate,
                                  view: s.view,
                                  markersFor: s.markersFor,
                                  onSelectDate: cubit.selectDate,
                                  onChangeFocused: cubit.changeFocused,
                                  today: today,
                                ),
                                const Divider(height: 1),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          agendaFullDateLabel(s.selectedDate),
                                          style: t.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                                        ),
                                      ),
                                      Text(
                                        '${entries.length} agenda',
                                        style: t.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (entries.isEmpty)
                            const SliverToBoxAdapter(
                              child: EmptyState(
                                icon: TablerIcons.calendarOff,
                                title: 'Belum ada agenda di hari ini',
                                body: 'Ketuk + untuk menambah agenda baru.',
                              ),
                            )
                          else
                            SliverPadding(
                              padding: const EdgeInsets.only(bottom: 96),
                              sliver: SliverList.builder(
                                itemCount: entries.length,
                                itemBuilder: (context, i) {
                                  final entry = entries[i];
                                  return AgendaEntryTile(
                                    item: entry,
                                    onTap: entry.isTodo
                                        ? () => cubit.toggleTodo(entry.listName!, entry.path!)
                                        : () => openEventSheet(context, cubit, event: entry.event),
                                    onToggleTodo: entry.isTodo
                                        ? () => cubit.toggleTodo(entry.listName!, entry.path!)
                                        : null,
                                  );
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
          ),
        );
      },
    );
  }
}

class _ConnectBanner extends StatelessWidget {
  const _ConnectBanner({required this.onConnect});

  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(TablerIcons.brandGoogle, size: 18, color: scheme.onSecondaryContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Hubungkan Google Calendar untuk sinkronisasi otomatis',
              style: t.textTheme.bodySmall?.copyWith(color: scheme.onSecondaryContainer),
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: onConnect,
            child: const Text('Hubungkan'),
          ),
        ],
      ),
    );
  }
}
