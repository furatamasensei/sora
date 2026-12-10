import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:go_router/go_router.dart';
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
import 'widgets/event_detail_sheet.dart';
import 'widgets/event_sheet.dart';
import 'package:sora/core/widgets/edge_fade.dart';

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
class AgendaPage extends StatefulWidget {
  const AgendaPage({super.key, this.clock, this.initialDate});

  final DateTime Function()? clock;

  /// The day to open on, from a search result or a reminder; today when null.
  final DateTime? initialDate;

  @override
  State<AgendaPage> createState() => _AgendaPageState();
}

class _AgendaPageState extends State<AgendaPage> {
  late final AgendaCubit _cubit = AgendaCubit(
    agenda: context.read<AgendaRepository>(),
    todo: context.read<TodoRepository>(),
    calendar: context.read<CalendarRepository>(),
    clock: widget.clock,
    initialDate: widget.initialDate,
  )..load();

  @override
  void didUpdateWidget(covariant AgendaPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.initialDate;
    if (next != null && next != oldWidget.initialDate) {
      _cubit.selectDate(next);
    }
  }

  @override
  void dispose() {
    _cubit.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BlocProvider.value(
    value: _cubit,
    child: _AgendaView(clock: widget.clock ?? DateTime.now),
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
            if (!s.connected) const _IntegrationsLink(),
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

        // the chosen day as a heading: its weekday large, the date under it, the count as a pill
        final locale = Localizations.localeOf(context).toLanguageTag();
        final header = Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 16, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _sameDay(s.selectedDate, today) ? l10n.agendaToday : DateFormat.EEEE(locale).format(s.selectedDate),
                      style: t.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      agendaFullDateLabel(context, s.selectedDate),
                      style: t.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(color: scheme.secondaryContainer, borderRadius: BorderRadius.circular(20)),
                child: Text(
                  l10n.agendaCount(entries.length),
                  style: t.textTheme.labelLarge?.copyWith(color: scheme.onSecondaryContainer),
                ),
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
                : () => openEventDetail(context, cubit, entry.event!),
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
            appBar: FadeAppBar(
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
                // syncing only exists once Calendar is installed (Integrasi); no nudge anywhere else
                if (s.connected)
                  IconButton(
                    tooltip: l10n.agendaSyncTooltip,
                    onPressed: s.syncing ? null : cubit.syncNow,
                    icon: s.syncing
                        ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(TablerIcons.refresh, size: 20),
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
                    onRefresh: () => cubit.load(force: true),
                    child: expanded
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SizedBox(
                                width: 400,
                                child: ListView(
                                  padding: const EdgeInsets.only(bottom: 96),
                                  children: [calendar],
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

/// Where the connect banner used to be: a quiet way to the Integrasi page, never a request to connect Google.
class _IntegrationsLink extends StatelessWidget {
  const _IntegrationsLink();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          style: TextButton.styleFrom(
            foregroundColor: t.colorScheme.onSurfaceVariant,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            minimumSize: const Size(0, 32),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: () => context.push('/integrations'),
          child: Text(context.l10n.integrationsTitle, style: t.textTheme.labelMedium),
        ),
      ),
    );
  }
}
