import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../l10n/l10n.dart';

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

/// The row of day cells, as tall at any text size.
const _rowHeight = 48.0;

/// A one-week strip, swiped week by week: the agenda is about this week, so there is no month view or picker.
class CalendarGrid extends StatefulWidget {
  const CalendarGrid({
    super.key,
    required this.focusedDate,
    required this.selectedDate,
    required this.markersFor,
    required this.onSelectDate,
    required this.onChangeFocused,
    this.today,
  });

  final DateTime focusedDate;
  final DateTime selectedDate;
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

  /// How many days [d] comes after the week's first day (0 is Sunday, as Material keeps it).
  static int _offset(DateTime d, int firstDay) => (d.weekday % 7 - firstDay + 7) % 7;

  // pages count weeks from a fixed week, so any date has its page and the pager never runs out
  int _pageOf(DateTime d) {
    final days = DateTime.utc(d.year, d.month, d.day).difference(_weekZero).inDays;
    return (days / 7).floor();
  }

  /// The week's first day.
  DateTime _dateOf(int page) {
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

  /// The seven days of the week [focused] starts.
  List<DateTime> _week(DateTime focused) => [
    for (var i = 0; i < 7; i++) DateTime(focused.year, focused.month, focused.day - _offset(focused, _firstDay) + i),
  ];

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final l10n = context.l10n;
    final locale = _locale(context);
    final now = widget.today ?? DateTime.now();
    final todayDay = DateTime(now.year, now.month, now.day);
    final prevTip = l10n.agendaPrevWeek;
    final nextTip = l10n.agendaNextWeek;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(tooltip: prevTip, icon: const Icon(TablerIcons.chevronLeft, size: 20), onPressed: () => _step(-1)),
              Expanded(
                child: Text(
                  agendaMonthYearLabel(context, widget.focusedDate),
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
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
          SizedBox(
            height: _rowHeight,
            child: PageView.builder(
              controller: _pages,
              onPageChanged: _turned,
              itemBuilder: (context, page) => Row(
                children: [
                  for (final day in _week(_dateOf(page)))
                    Expanded(
                      child: _DayCell(
                        day: day,
                        isSelected: _sameDay(day, widget.selectedDate),
                        isToday: _sameDay(day, todayDay),
                        markers: widget.markersFor(day),
                        onTap: () => widget.onSelectDate(day),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.isSelected,
    required this.isToday,
    required this.markers,
    required this.onTap,
  });

  final DateTime day;
  final bool isSelected;
  final bool isToday;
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
      textColor = scheme.primary;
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
            Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isSelected ? scheme.primary : null,
                border: isToday && !isSelected ? Border.all(color: scheme.primary, width: 1.5) : null,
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
