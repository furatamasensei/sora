import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../app/week_start_cubit.dart';
import '../../../core/layout/window_size.dart';
import '../../../core/load_status.dart';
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

  late final _days = PageController(initialPage: agendaDayPage(_cubit.state.selectedDate));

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
    _days.dispose();
    _cubit.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BlocProvider.value(
    value: _cubit,
    child: _AgendaView(clock: widget.clock ?? DateTime.now, days: _days),
  );
}

class _AgendaView extends StatelessWidget {
  const _AgendaView({required this.clock, required this.days});

  /// The day pager's controller: the week strip reads its position to move the chosen day's glass with the finger.
  final PageController days;

  final DateTime Function() clock;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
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
        // a computer's window shows the week beside the day, a phone stacks them
        final expanded = WindowSize.of(context) == WindowSize.expanded;

        final calendar = Column(
          children: [
            if (!s.connected) const _IntegrationsLink(),
            CalendarGrid(
              // a new first day lays the strip out afresh
              key: ValueKey(context.watch<WeekStartCubit>().state),
              focusedDate: s.focusedDate,
              selectedDate: s.selectedDate,
              onSelectDate: cubit.selectDate,
              onChangeFocused: cubit.changeFocused,
              today: today,
              days: days,
              busyOn: s.busyOn,
            ),
          ],
        );

        // the day as a chip, the root the day's tree line hangs from
        Widget header(DateTime day) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Chip(
              // no tap-target margin: the first row's line reaches up through the 4 below and meets the chip
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              // the cards' colour, so the root reads as part of the tree
              backgroundColor: Theme.of(context).cardTheme.color ?? Theme.of(context).colorScheme.surfaceContainerLow,
              label: Text(
                agendaFullDateLabel(context, day),
                style: t.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w500),
              ),
            ),
          ),
        );

        return IgnoreKeyboard(
          child: Scaffold(
            appBar: FadeAppBar(
              title: Text(l10n.agendaTitle),
              actions: [
                // follows the finger like the strip: it fades and grows in as the days slide away from today
                AnimatedBuilder(
                  animation: days,
                  builder: (context, child) {
                    final page = days.hasClients && days.position.hasContentDimensions
                        ? days.page!
                        : agendaDayPage(s.selectedDate).toDouble();
                    final v = Curves.easeOut.transform((page - agendaDayPage(today)).abs().clamp(0.0, 1.0));
                    return IgnorePointer(
                      ignoring: v < 0.5,
                      child: ClipRect(
                        child: Align(
                          widthFactor: v,
                          child: Opacity(opacity: v, child: Transform.scale(scale: 0.8 + 0.2 * v, child: child)),
                        ),
                      ),
                    );
                  },
                  child: TextButton(onPressed: cubit.jumpToday, child: Text(l10n.agendaToday)),
                ),
                // syncing only exists once Calendar is installed (Integrasi); no nudge anywhere else
                if (s.connected)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: 4, end: 12),
                    child: Tooltip(
                      message: l10n.agendaSyncTooltip,
                      // a pill with only its word; it greys out while a sync runs
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(shape: const StadiumBorder()),
                        onPressed: s.syncing ? null : cubit.syncNow,
                        child: Text(l10n.agendaSync),
                      ),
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
                : Builder(
                    builder: (context) {
                      // the days swipe and snap like tabs; the strip above follows the day shown
                      final days = _DayPager(
                        controller: this.days,
                        selected: s.selectedDate,
                        onDay: cubit.selectDate,
                        builder: (context, day) {
                          final all = s.entriesFor(day);
                          // a subtask already hangs under its dated parent's card: not a second row of its own
                          bool under(AgendaDisplayItem e) =>
                              e.isTodo &&
                              e.path!.length > 1 &&
                              all.any((p) => p.isTodo && p.listName == e.listName && p.path!.length == 1 && p.path!.first == e.path!.first);
                          final entries = [for (final e in all) if (!under(e)) e];
                          final rows = agendaRows(
                            context,
                            entries,
                            toggle: cubit.toggleTodo,
                            openEvent: (e) => openEventDetail(context, cubit, e),
                            toggleEvent: (e) => cubit.toggleEvent(e.id),
                          );
                          return RefreshIndicator(
                            onRefresh: () => cubit.load(force: true),
                            child: ListView.builder(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.only(bottom: 96),
                              itemCount: rows.length + 1,
                              itemBuilder: (context, i) {
                                if (i == 0) return header(day);
                                return rows[i - 1];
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
  const _DayPager({required this.controller, required this.selected, required this.onDay, required this.builder});
  final PageController controller;
  final DateTime selected;
  final ValueChanged<DateTime> onDay;
  final Widget Function(BuildContext context, DateTime day) builder;

  @override
  State<_DayPager> createState() => _DayPagerState();
}

class _DayPagerState extends State<_DayPager> {
  PageController get _pages => widget.controller;

  @override
  void didUpdateWidget(_DayPager old) {
    super.didUpdateWidget(old);
    final want = agendaDayPage(widget.selected);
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
  Widget build(BuildContext context) => PageView.builder(
    controller: _pages,
    onPageChanged: (page) {
      if (_sliding) return;
      final day = agendaPageDay(page);
      if (day != widget.selected) widget.onDay(day);
    },
    itemBuilder: (context, page) => widget.builder(context, agendaPageDay(page)),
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
