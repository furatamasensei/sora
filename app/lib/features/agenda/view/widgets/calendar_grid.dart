import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../l10n/l10n.dart';
import '../../../../core/layout/adaptive_sheet.dart';
import '../../bloc/agenda_cubit.dart';

/// The current language, for intl's month, weekday and date names.
String _locale(BuildContext context) => Localizations.localeOf(context).toLanguageTag();

/// One formatter per pattern and language: building a DateFormat parses its pattern, and the grid asked for one on
/// every label of every build (profiled in the page-open frame).
final _formats = <(String, String), DateFormat>{};
DateFormat _format(String pattern, String locale) => _formats[(pattern, locale)] ??= DateFormat(pattern, locale);

/// Month and year as the language writes them, e.g. "Desember 2026".
String agendaMonthYearLabel(BuildContext context, DateTime d) => _format(DateFormat.YEAR_MONTH, _locale(context)).format(d);

/// Weekday and short date as the language writes them, e.g. "Rabu, 2 Des 2026".
String agendaFullDateLabel(BuildContext context, DateTime d) => _format('EEEE, d MMM y', _locale(context)).format(d);

/// Short date as the language writes it, e.g. "2 Des 2026".
String agendaShortDateLabel(BuildContext context, DateTime d) => _format('d MMM y', _locale(context)).format(d);

/// Hours and minutes as HH:mm.
String agendaTimeLabel(int hour, int minute) =>
    '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

/// One row of day cells, as tall at any text size (the pager's height is computed from it).
const _rowHeight = 48.0;

/// Material 3 monthly grid / weekly strip calendar: swiped page by page (the next month slides in), and its title
/// opens a month and year picker.
class CalendarGrid extends StatefulWidget {
  const CalendarGrid({
    super.key,
    required this.focusedDate,
    required this.selectedDate,
    required this.view,
    required this.markersFor,
    required this.onSelectDate,
    required this.onChangeFocused,
    this.today,
  });

  final DateTime focusedDate;
  final DateTime selectedDate;
  final AgendaCalendarView view;
  final ({bool hasEvent, bool hasTodo}) Function(DateTime day) markersFor;
  final ValueChanged<DateTime> onSelectDate;
  final ValueChanged<DateTime> onChangeFocused;
  final DateTime? today;

  @override
  State<CalendarGrid> createState() => _CalendarGridState();
}

class _CalendarGridState extends State<CalendarGrid> {
  PageController? _pages;
  int _firstDay = 0;

  bool get _month => widget.view == AgendaCalendarView.month;

  /// How many days [d] comes after the week's first day (0 is Sunday, as Material keeps it).
  static int _offset(DateTime d, int firstDay) => (d.weekday % 7 - firstDay + 7) % 7;

  // pages count months from year 0, or weeks from a fixed week, so any date has its page and the pager never runs out
  int _pageOf(DateTime d) {
    if (_month) return d.year * 12 + d.month - 1;
    final days = DateTime.utc(d.year, d.month, d.day).difference(_weekZero).inDays;
    return (days / 7).floor();
  }

  /// The month's first day, or the week's first day.
  DateTime _dateOf(int page) {
    if (_month) return DateTime(page ~/ 12, page % 12 + 1, 1);
    final d = _weekZero.add(Duration(days: page * 7));
    return DateTime(d.year, d.month, d.day);
  }

  /// A week's first day: 2000-01-02 was a Sunday, moved to the first day the language uses.
  DateTime get _weekZero => DateTime.utc(2000, 1, 2 + _firstDay);

  // keepPage off: the page to show is always the focused date's, never one PageStorage kept from an earlier visit
  PageController _pager() => PageController(initialPage: _pageOf(widget.focusedDate), keepPage: false);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // the week starts on the day the language and region put first (Sunday in the US, Monday in Brazil)
    final first = MaterialLocalizations.of(context).firstDayOfWeekIndex;
    if (_pages == null || first != _firstDay) {
      _firstDay = first;
      _pages?.dispose();
      _pages = _pager();
    }
  }

  @override
  void didUpdateWidget(CalendarGrid old) {
    super.didUpdateWidget(old);
    final pages = _pages!;
    if (old.view != widget.view) {
      pages.dispose();
      _pages = _pager();
      return;
    }
    // moved from outside (Today, the picker): the pager follows
    final want = _pageOf(widget.focusedDate);
    if (pages.hasClients && pages.page?.round() != want) pages.jumpToPage(want);
  }

  @override
  void dispose() {
    _pages?.dispose();
    super.dispose();
  }

  void _step(int delta) =>
      _pages!.animateToPage(_pageOf(widget.focusedDate) + delta, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);

  void _turned(int page) {
    if (page == _pageOf(widget.focusedDate)) return;
    widget.onChangeFocused(_dateOf(page));
  }

  Future<void> _pickMonth() async {
    final picked = await showAdaptiveSheet<DateTime>(
      context,
      builder: (_) => _MonthYearPicker(initial: widget.focusedDate, today: widget.today ?? DateTime.now()),
    );
    if (picked != null && mounted) widget.onChangeFocused(picked);
  }

  static int _rowsIn(DateTime month, int firstDay) {
    final lead = _offset(DateTime(month.year, month.month, 1), firstDay);
    final days = DateTime(month.year, month.month + 1, 0).day;
    return ((lead + days) / 7).ceil();
  }

  List<List<DateTime>> _rows(DateTime focused) {
    if (!_month) {
      final start = DateTime(focused.year, focused.month, focused.day - _offset(focused, _firstDay));
      return [
        [for (var i = 0; i < 7; i++) DateTime(start.year, start.month, start.day + i)],
      ];
    }
    final lead = _offset(DateTime(focused.year, focused.month, 1), _firstDay);
    return [
      for (var r = 0; r < _rowsIn(focused, _firstDay); r++)
        [for (var c = 0; c < 7; c++) DateTime(focused.year, focused.month, 1 - lead + r * 7 + c)],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final l10n = context.l10n;
    final locale = _locale(context);
    final now = widget.today ?? DateTime.now();
    final todayDay = DateTime(now.year, now.month, now.day);
    final prevTip = _month ? l10n.agendaPrevMonth : l10n.agendaPrevWeek;
    final nextTip = _month ? l10n.agendaNextMonth : l10n.agendaNextWeek;
    final rows = _month ? _rowsIn(widget.focusedDate, _firstDay) : 1;

    // the calendar sits on its own rounded card, apart from the day's list below it
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
      decoration: BoxDecoration(color: scheme.surfaceContainer, borderRadius: BorderRadius.circular(28)),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(tooltip: prevTip, icon: const Icon(TablerIcons.chevronLeft, size: 20), onPressed: () => _step(-1)),
              Expanded(
                child: Center(
                  child: Tooltip(
                    message: l10n.agendaPickMonth,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: _pickMonth,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                agendaMonthYearLabel(context, widget.focusedDate),
                                overflow: TextOverflow.ellipsis,
                                style: t.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ),
                            Icon(TablerIcons.chevronDown, size: 18, color: scheme.onSurfaceVariant),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              IconButton(tooltip: nextTip, icon: const Icon(TablerIcons.chevronRight, size: 20), onPressed: () => _step(1)),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: Center(
                    child: Text(
                      // 2024-01-07 is a Sunday: that week has every day's short name
                      DateFormat.E(locale).format(DateTime(2024, 1, 7 + (_firstDay + i) % 7)),
                      style: t.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          // a 5-row month and a 6-row one differ in height: the box eases between them as the page turns
          AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            height: rows * _rowHeight,
            child: PageView.builder(
              // a new pager per view: one kept across the switch absorbs the old position, so a month's page index
              // (~24 000) was read as weeks from 2000, i.e. the year 2466
              key: ValueKey(widget.view),
              controller: _pages,
              onPageChanged: _turned,
              itemBuilder: (context, page) {
                final focused = _dateOf(page);
                return ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.topCenter,
                    maxHeight: double.infinity,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final row in _rows(focused))
                          SizedBox(
                            height: _rowHeight,
                            child: Row(
                              children: [
                                for (final day in row)
                                  Expanded(
                                    child: _DayCell(
                                      day: day,
                                      isSelected: _sameDay(day, widget.selectedDate),
                                      isToday: _sameDay(day, todayDay),
                                      isOutsideMonth: _month && day.month != focused.month,
                                      markers: widget.markersFor(day),
                                      onTap: () => widget.onSelectDate(day),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

/// The month and year picker the calendar's title opens: a year row and the twelve months.
class _MonthYearPicker extends StatefulWidget {
  const _MonthYearPicker({required this.initial, required this.today});
  final DateTime initial;
  final DateTime today;

  @override
  State<_MonthYearPicker> createState() => _MonthYearPickerState();
}

class _MonthYearPickerState extends State<_MonthYearPicker> {
  late int _year = widget.initial.year;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final locale = _locale(context);
    final l10n = context.l10n;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                IconButton(tooltip: '${_year - 1}', icon: const Icon(TablerIcons.chevronLeft, size: 20), onPressed: () => setState(() => _year--)),
                Expanded(
                  child: Text('$_year', textAlign: TextAlign.center, style: t.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
                ),
                IconButton(tooltip: '${_year + 1}', icon: const Icon(TablerIcons.chevronRight, size: 20), onPressed: () => setState(() => _year++)),
              ],
            ),
            const SizedBox(height: 8),
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 2.4,
              children: [
                for (var m = 1; m <= 12; m++)
                  Builder(
                    builder: (context) {
                      final shown = _year == widget.initial.year && m == widget.initial.month;
                      final now = _year == widget.today.year && m == widget.today.month;
                      return Material(
                        color: shown ? scheme.primary : scheme.surfaceContainerHigh,
                        shape: StadiumBorder(side: now && !shown ? BorderSide(color: scheme.primary, width: 1.5) : BorderSide.none),
                        child: InkWell(
                          customBorder: const StadiumBorder(),
                          onTap: () => Navigator.pop(context, DateTime(_year, m, 1)),
                          child: Center(
                            child: Text(
                              DateFormat.MMM(locale).format(DateTime(_year, m)),
                              style: t.textTheme.labelLarge?.copyWith(color: shown ? scheme.onPrimary : scheme.onSurface),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => Navigator.pop(context, DateTime(widget.today.year, widget.today.month, 1)),
                child: Text(l10n.agendaToday),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.isSelected,
    required this.isToday,
    required this.isOutsideMonth,
    required this.markers,
    required this.onTap,
  });

  final DateTime day;
  final bool isSelected;
  final bool isToday;
  final bool isOutsideMonth;
  final ({bool hasEvent, bool hasTodo}) markers;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    final Color textColor;
    if (isSelected) {
      textColor = scheme.onPrimary;
    } else if (isToday) {
      textColor = scheme.onPrimaryContainer;
    } else if (isOutsideMonth) {
      textColor = scheme.onSurfaceVariant.withValues(alpha: 0.45);
    } else {
      textColor = scheme.onSurface;
    }

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 34,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                color: isSelected
                    ? scheme.primary
                    : isToday
                    ? scheme.primaryContainer
                    : null,
              ),
              child: Text(
                '${day.day}',
                style: t.textTheme.bodyMedium?.copyWith(
                  color: textColor,
                  fontWeight: isSelected || isToday ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
            const SizedBox(height: 3),
            SizedBox(
              height: 5,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (markers.hasEvent) _Dot(color: scheme.primary),
                  if (markers.hasEvent && markers.hasTodo) const SizedBox(width: 3),
                  if (markers.hasTodo) _Dot(color: scheme.tertiary),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 5,
    height: 5,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}
