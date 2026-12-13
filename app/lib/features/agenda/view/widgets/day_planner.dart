import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/week_start_cubit.dart';
import '../../../../core/layout/window_size.dart';
import '../../../../core/widgets/edge_fade.dart';
import '../../../../core/widgets/readable.dart';
import '../../../../l10n/l10n.dart';
import '../../../meds/data/med_days.dart' show DayMark;
import 'agenda_entry_tile.dart' show treeRows;
import 'calendar_grid.dart';

/// A page built like the Agenda: the week strip, the chosen day's list, and the day pager between them. The Obat page
/// is this with other rows (specs/045), so the layout lives here once and both pages use it.
class DayPlanner extends StatefulWidget {
  const DayPlanner({
    super.key,
    required this.title,
    required this.clock,
    required this.focusedDate,
    required this.selectedDate,
    required this.onSelectDate,
    required this.onChangeFocused,
    required this.onToday,
    required this.dayHeader,
    required this.emptyTitle,
    required this.emptyBody,
    required this.builder,
    this.actions = const [],
    this.aboveGrid,
    this.fab,
    this.loading = false,
    this.busyOn,
    this.markOn,
    this.onRefresh,
  });

  final String title;

  /// "Now", for today's mark in the strip.
  final DateTime Function() clock;

  final DateTime focusedDate;
  final DateTime selectedDate;
  final ValueChanged<DateTime> onSelectDate;
  final ValueChanged<DateTime> onChangeFocused;
  final VoidCallback onToday;

  /// The day's heading, written by the page (the same date in the app's language).
  final String Function(BuildContext context, DateTime day) dayHeader;

  /// What a day with nothing on it says, in a quiet card on the tree line.
  final String emptyTitle;
  final String emptyBody;

  /// The chosen day's rows.
  final List<Widget> Function(BuildContext context, DateTime day) builder;

  /// The page's own app bar actions, after Today.
  final List<Widget> actions;

  /// What the page puts above the strip (the Agenda's quiet way to Integrasi).
  final Widget? aboveGrid;

  final Widget? fab;
  final bool loading;

  /// Whether a day has anything on it: its square is card gray, the others a fainter gray.
  final bool Function(DateTime day)? busyOn;

  /// What a day shows instead of its number: a green check, a red mark, or nothing.
  final DayMark? Function(DateTime day)? markOn;

  /// Pulling the list down reloads; a page with nothing to reload leaves it out.
  final Future<void> Function()? onRefresh;

  @override
  State<DayPlanner> createState() => _DayPlannerState();
}

class _DayPlannerState extends State<DayPlanner> {
  late final _days = PageController(initialPage: agendaDayPage(widget.selectedDate));

  @override
  void dispose() {
    _days.dispose();
    super.dispose();
  }

  DateTime get _today {
    final now = widget.clock();
    return DateTime(now.year, now.month, now.day);
  }

  Widget get _empty => _EmptyCard(title: widget.emptyTitle, body: widget.emptyBody);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final today = _today;
    // a computer's window shows the week beside the day, a phone stacks them
    final expanded = WindowSize.of(context) == WindowSize.expanded;

    final calendar = Column(
      children: [
        if (widget.aboveGrid != null) widget.aboveGrid!,
        CalendarGrid(
          // a new first day lays the strip out afresh
          key: ValueKey(context.watch<WeekStartCubit>().state),
          focusedDate: widget.focusedDate,
          selectedDate: widget.selectedDate,
          onSelectDate: widget.onSelectDate,
          onChangeFocused: widget.onChangeFocused,
          today: today,
          days: _days,
          busyOn: widget.busyOn,
          markOn: widget.markOn,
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
          backgroundColor: t.cardTheme.color ?? t.colorScheme.surfaceContainerLow,
          label: Text(
            widget.dayHeader(context, day),
            style: t.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w500),
          ),
        ),
      ),
    );

    return Scaffold(
      appBar: FadeAppBar(
        title: Text(widget.title),
        actions: [
          // follows the finger like the strip: it fades and grows in as the days slide away from today
          AnimatedBuilder(
            animation: _days,
            builder: (context, child) {
              final page = _days.hasClients && _days.position.hasContentDimensions
                  ? _days.page!
                  : agendaDayPage(widget.selectedDate).toDouble();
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
            child: TextButton(onPressed: widget.onToday, child: Text(context.l10n.agendaToday)),
          ),
          ...widget.actions,
        ],
      ),
      floatingActionButton: widget.fab,
      body: widget.loading
          ? const Center(child: CircularProgressIndicator())
          : Builder(
              builder: (context) {
                // the days swipe and snap like tabs; the strip above follows the day shown
                final days = _DayPager(
                  controller: _days,
                  selected: widget.selectedDate,
                  onDay: widget.onSelectDate,
                  builder: (context, day) {
                    final rows = widget.builder(context, day);
                    // an empty day keeps the tree: one quiet card on the line, in place of a centred icon and text
                    final items = rows.isEmpty ? treeRows([_empty]) : rows;
                    final list = ListView.builder(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.only(bottom: 96),
                      itemCount: items.length + 1,
                      itemBuilder: (context, i) => i == 0 ? header(day) : items[i - 1],
                    );
                    return widget.onRefresh == null
                        ? list
                        : RefreshIndicator(onRefresh: widget.onRefresh!, child: list);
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
                          children: [calendar, const Divider(height: 1), Expanded(child: days)],
                        ),
                      );
              },
            ),
    );
  }
}


/// What an empty day shows on its tree line.
class _EmptyCard extends StatelessWidget {
  const _EmptyCard({required this.title, required this.body});
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        title: Text(title, style: TextStyle(color: t.colorScheme.onSurfaceVariant)),
        subtitle: Text(body),
      ),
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

  bool _sliding = false;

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
