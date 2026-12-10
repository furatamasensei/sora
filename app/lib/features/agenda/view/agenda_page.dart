import 'package:flutter_bloc/flutter_bloc.dart';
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
import '../data/agenda_event.dart';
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

/// Unified built-in schedule screen: a one-week strip and the chosen day's events + dated to-dos.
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
        // a computer's window shows the week beside the day, a phone stacks them
        final expanded = WindowSize.of(context) == WindowSize.expanded;

        final calendar = Column(
          children: [
            if (!s.connected) const _IntegrationsLink(),
            CalendarGrid(
              focusedDate: s.focusedDate,
              selectedDate: s.selectedDate,
              markersFor: s.markersFor,
              onSelectDate: cubit.selectDate,
              onChangeFocused: cubit.changeFocused,
              today: today,
            ),
          ],
        );

        Widget header(DateTime day, int count) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  agendaFullDateLabel(context, day),
                  style: t.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                l10n.agendaCount(count),
                style: t.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        );

        Widget tile(BuildContext context, AgendaDisplayItem entry) => AgendaEntryTile(
          item: entry,
          onTap: entry.isTodo
              ? () => cubit.toggleTodo(entry.listName!, entry.path!)
              : () => openEventDetail(context, cubit, entry.event!),
          onToggleTodo: entry.isTodo ? () => cubit.toggleTodo(entry.listName!, entry.path!) : null,
        );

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
                : Builder(
                    builder: (context) {
                      // the days swipe and snap like tabs; the strip above follows the day shown
                      final days = _DayPager(
                        selected: s.selectedDate,
                        onDay: cubit.selectDate,
                        builder: (context, day) {
                          final entries = s.entriesFor(day);
                          return RefreshIndicator(
                            onRefresh: () => cubit.load(force: true),
                            child: ListView.builder(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.only(bottom: 96),
                              itemCount: entries.isEmpty ? 2 : entries.length + 1,
                              itemBuilder: (context, i) {
                                if (i == 0) return header(day, entries.length);
                                return entries.isEmpty ? empty : tile(context, entries[i - 1]);
                              },
                            ),
                          );
                        },
                      );
                      return expanded
                          ? Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SizedBox(width: 400, child: Column(children: [calendar])),
                                const VerticalDivider(width: 1),
                                Expanded(child: days),
                              ],
                            )
                          : Readable(
                              child: Column(
                                children: [
                                  calendar,
                                  const Divider(height: 1),
                                  Expanded(child: days),
                                ],
                              ),
                            );
                    },
                  ),
          ),
        );
      },
    );
  }
}

/// The chosen day's list, one page per day: a swipe moves a day and snaps; a day picked elsewhere (the strip, Today)
/// slides the pager to it.
class _DayPager extends StatefulWidget {
  const _DayPager({required this.selected, required this.onDay, required this.builder});
  final DateTime selected;
  final ValueChanged<DateTime> onDay;
  final Widget Function(BuildContext context, DateTime day) builder;

  @override
  State<_DayPager> createState() => _DayPagerState();
}

class _DayPagerState extends State<_DayPager> {
  // pages count days from a fixed day (UTC, so a daylight-saving change never skips one)
  static final _zero = DateTime.utc(2000);
  static int _pageOf(DateTime d) => DateTime.utc(d.year, d.month, d.day).difference(_zero).inDays;
  static DateTime _dayOf(int page) {
    final d = _zero.add(Duration(days: page));
    return DateTime(d.year, d.month, d.day);
  }

  late final _pages = PageController(initialPage: _pageOf(widget.selected));

  @override
  void didUpdateWidget(_DayPager old) {
    super.didUpdateWidget(old);
    final want = _pageOf(widget.selected);
    if (!_pages.hasClients || _pages.page?.round() == want) return;
    // a near day slides in, a far one (Today after a long swipe) jumps
    if ((_pages.page! - want).abs() > 7) {
      _pages.jumpToPage(want);
      return;
    }
    // the days slid past on the way are not picks: the strip stays on the target
    _sliding = true;
    _pages
        .animateToPage(want, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic)
        .whenComplete(() => _sliding = false);
  }

  bool _sliding = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PageView.builder(
    controller: _pages,
    onPageChanged: (page) {
      if (_sliding) return;
      final day = _dayOf(page);
      if (day != widget.selected) widget.onDay(day);
    },
    itemBuilder: (context, page) => widget.builder(context, _dayOf(page)),
  );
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
