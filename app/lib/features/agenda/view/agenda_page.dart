import 'dart:io';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/layout/window_size.dart';
import '../../../core/load_status.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/keyboard_inset.dart';
import '../../../core/widgets/readable.dart';
import '../../../l10n/l10n.dart';
import '../../calendar/data/calendar_repository.dart';
import '../../todo/data/todo_repository.dart';
import '../bloc/agenda_cubit.dart';
import '../data/agenda_repository.dart';
import 'widgets/agenda_entry_tile.dart';
import 'widgets/calendar_grid.dart';
import 'widgets/event_sheet.dart';

/// A one-shot note from the cubit, in the user's language.
String agendaMessageText(BuildContext context, AgendaMessage message) {
  final l10n = context.l10n;
  return switch (message) {
    AgendaMessage.saved => l10n.agendaSaved,
    AgendaMessage.deleted => l10n.agendaDeleted,
    AgendaMessage.synced => l10n.agendaSynced,
    AgendaMessage.saveFailed => l10n.agendaSaveFailed,
    AgendaMessage.deleteFailed => l10n.agendaDeleteFailed,
    AgendaMessage.notConnected => l10n.agendaNotConnected,
    AgendaMessage.connected => l10n.agendaConnected,
    AgendaMessage.syncFailed => l10n.agendaSyncFailed,
    AgendaMessage.connectFailed => l10n.agendaConnectFailed,
  };
}

/// Unified built-in schedule screen showing monthly/weekly calendar and daily events + dated to-dos.
class AgendaPage extends StatelessWidget {
  const AgendaPage({super.key, this.clock, this.canConnectGoogle});

  final DateTime Function()? clock;
  final bool? canConnectGoogle;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (ctx) => AgendaCubit(
      agenda: ctx.read<AgendaRepository>(),
      todo: ctx.read<TodoRepository>(),
      calendar: ctx.read<CalendarRepository>(),
      clock: clock,
    )..load(),
    child: _AgendaView(
      clock: clock ?? DateTime.now,
      canConnectGoogle: canConnectGoogle ?? Platform.isAndroid,
    ),
  );
}

class _AgendaView extends StatelessWidget {
  const _AgendaView({required this.clock, required this.canConnectGoogle});

  final DateTime Function() clock;
  final bool canConnectGoogle;

  bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final l10n = context.l10n;
    final cubit = context.read<AgendaCubit>();

    return BlocConsumer<AgendaCubit, AgendaState>(
      listenWhen: (a, b) => b.messageId != a.messageId && b.message != null,
      listener: (context, s) => ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(agendaMessageText(context, s.message!)))),
      builder: (context, s) {
        final now = clock();
        final today = DateTime(now.year, now.month, now.day);
        final showTodayBtn = !_sameDay(s.selectedDate, today);
        final entries = s.entriesFor(s.selectedDate);
        // a computer's window shows the month beside the day, a phone stacks them
        final expanded = WindowSize.of(context) == WindowSize.expanded;

        final calendar = Column(
          children: [
            if (!s.connected) _ConnectBanner(canConnect: canConnectGoogle, onConnect: cubit.connectGoogle),
            CalendarGrid(
              focusedDate: s.focusedDate,
              selectedDate: s.selectedDate,
              view: s.view,
              markersFor: s.markersFor,
              onSelectDate: cubit.selectDate,
              onChangeFocused: cubit.changeFocused,
              today: today,
            ),
          ],
        );

        final header = Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  agendaFullDateLabel(context, s.selectedDate),
                  style: t.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                l10n.agendaCount(entries.length),
                style: t.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        );

        Widget tile(BuildContext context, int i) {
          final entry = entries[i];
          return AgendaEntryTile(
            item: entry,
            onTap: entry.isTodo
                ? () => cubit.toggleTodo(entry.listName!, entry.path!)
                : () => openEventSheet(context, cubit, event: entry.event),
            onToggleTodo: entry.isTodo ? () => cubit.toggleTodo(entry.listName!, entry.path!) : null,
          );
        }

        final empty = EmptyState(
          icon: TablerIcons.calendarOff,
          title: l10n.agendaEmptyTitle,
          body: l10n.agendaEmptyBody,
        );

        return IgnoreKeyboard(
          child: Scaffold(
            appBar: AppBar(
              title: Text(l10n.agendaTitle),
              actions: [
                if (showTodayBtn)
                  TextButton(
                    onPressed: cubit.jumpToday,
                    child: Text(l10n.agendaToday),
                  ),
                IconButton(
                  tooltip: s.view == AgendaCalendarView.month ? l10n.agendaViewWeek : l10n.agendaViewMonth,
                  icon: Icon(
                    s.view == AgendaCalendarView.month ? TablerIcons.calendarWeek : TablerIcons.calendarMonth,
                    size: 20,
                  ),
                  onPressed: cubit.toggleView,
                ),
                IconButton(
                  tooltip: s.connected || !canConnectGoogle ? l10n.agendaSyncTooltip : l10n.agendaConnectTooltip,
                  onPressed: s.syncing
                      ? null
                      : () {
                          if (s.connected) {
                            cubit.syncNow();
                          } else if (canConnectGoogle) {
                            cubit.connectGoogle();
                          } else {
                            ScaffoldMessenger.of(context)
                              ..hideCurrentSnackBar()
                              ..showSnackBar(SnackBar(content: Text(l10n.agendaConnectOnPhone)));
                          }
                        },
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
              tooltip: l10n.agendaAdd,
              onPressed: () => openEventSheet(context, cubit, initialDate: s.selectedDate),
              child: const Icon(TablerIcons.plus),
            ),
            body: s.status == LoadStatus.loading && s.events.isEmpty && s.todos.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: cubit.load,
                    child: expanded
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SizedBox(
                                width: 400,
                                child: ListView(
                                  padding: const EdgeInsets.only(bottom: 96),
                                  children: [calendar, const Divider(height: 1)],
                                ),
                              ),
                              const VerticalDivider(width: 1),
                              Expanded(
                                child: Column(
                                  children: [
                                    header,
                                    Expanded(
                                      child: entries.isEmpty
                                          ? ListView(children: [empty])
                                          : ListView.builder(
                                              padding: const EdgeInsets.only(bottom: 96),
                                              itemCount: entries.length,
                                              itemBuilder: tile,
                                            ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          )
                        : Readable(
                            child: CustomScrollView(
                              physics: const AlwaysScrollableScrollPhysics(),
                              slivers: [
                                SliverToBoxAdapter(child: calendar),
                                const SliverToBoxAdapter(child: Divider(height: 1)),
                                SliverToBoxAdapter(child: header),
                                if (entries.isEmpty)
                                  SliverToBoxAdapter(child: empty)
                                else
                                  SliverPadding(
                                    padding: const EdgeInsets.only(bottom: 96),
                                    sliver: SliverList.builder(itemCount: entries.length, itemBuilder: tile),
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
  const _ConnectBanner({required this.canConnect, required this.onConnect});

  final bool canConnect;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final l10n = context.l10n;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: EdgeInsets.symmetric(horizontal: 14, vertical: canConnect ? 8 : 12),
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
              canConnect ? l10n.agendaConnectBanner : l10n.agendaConnectBannerPhone,
              style: t.textTheme.bodySmall?.copyWith(color: scheme.onSecondaryContainer),
            ),
          ),
          if (canConnect) ...[
            const SizedBox(width: 8),
            TextButton(
              onPressed: onConnect,
              child: Text(l10n.agendaConnect),
            ),
          ],
        ],
      ),
    );
  }
}
