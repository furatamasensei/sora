import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';


/// The current language, for intl's month, weekday and date names.
String _locale(BuildContext context) => Localizations.localeOf(context).toLanguageTag();

/// One formatter per pattern and language: building a DateFormat parses its pattern, and the grid asked for one on
/// every label of every build (profiled in the page-open frame).
final _formats = <(String, String), DateFormat>{};
DateFormat _format(String pattern, String locale) => _formats[(pattern, locale)] ??= DateFormat(pattern, locale);


/// Weekday and short date as the language writes them, e.g. "Rabu, 2 Des 2026".
String agendaFullDateLabel(BuildContext context, DateTime d) => _format('EEEE, d MMM y', _locale(context)).format(d);

/// Short date as the language writes it, e.g. "2 Des 2026".
String agendaShortDateLabel(BuildContext context, DateTime d) => _format('d MMM y', _locale(context)).format(d);

/// Hours and minutes as HH:mm.
String agendaTimeLabel(int hour, int minute) =>
    '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

// The agenda's day pager counts days from a fixed day (UTC, so a daylight-saving change never skips one).
final _dayZero = DateTime.utc(2000);

/// The day pager's page showing [d].
int agendaDayPage(DateTime d) => DateTime.utc(d.year, d.month, d.day).difference(_dayZero).inDays;

/// The day the day pager's [page] shows.
DateTime agendaPageDay(int page) {
  final d = _dayZero.add(Duration(days: page));
  return DateTime(d.year, d.month, d.day);
}

/// The row of day cells, as tall at any text size.
const _rowHeight = 48.0;

/// A one-week strip, swiped week by week: the agenda is about this week, so it has no month title, view or picker.
class CalendarGrid extends StatefulWidget {
  const CalendarGrid({
    super.key,
    required this.focusedDate,
    required this.selectedDate,
    required this.onSelectDate,
    required this.onChangeFocused,
    this.today,
    this.days,
  });

  /// The day pager below, when there is one: the chosen day's glass follows its position as the finger moves.
  final PageController? days;

  final DateTime focusedDate;
  final DateTime selectedDate;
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
    final locale = _locale(context);
    final now = widget.today ?? DateTime.now();
    final todayDay = DateTime(now.year, now.month, now.day);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Column(
        children: [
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
              itemBuilder: (context, page) {
                final week = _week(_dateOf(page));
                final first = agendaDayPage(week.first);
                // both layers fill the row, so the glass and the numbers share one centre line
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    // the glass square sits where the day pager is, fractions included, so it moves with the finger
                    ListenableBuilder(
                      listenable: widget.days ?? const AlwaysStoppedAnimation(0),
                      builder: (context, _) {
                        final days = widget.days;
                        final moving = days != null && days.hasClients && days.position.haveDimensions;
                        final x = (moving ? days.page! : agendaDayPage(widget.selectedDate).toDouble()) - first;
                        if (x <= -1 || x >= 7) return const SizedBox.shrink();
                        return Align(
                          // centred on the row, like the day cell's number
                          alignment: Alignment(-1 + 2 * x / 6, 0),
                          child: const FractionallySizedBox(widthFactor: 1 / 7, child: Center(child: _Glass())),
                        );
                      },
                    ),
                    Row(
                      children: [
                        for (final day in week)
                          Expanded(
                            child: _DayCell(
                              day: day,
                              isSelected: _sameDay(day, widget.selectedDate),
                              isToday: _sameDay(day, todayDay),
                              onTap: () => widget.onSelectDate(day),
                            ),
                          ),
                      ],
                    ),
                  ],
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

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.isSelected,
    required this.isToday,
    required this.onTap,
  });

  final DateTime day;
  final bool isSelected;
  final bool isToday;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    final Color textColor;
    if (isSelected || isToday) {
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
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 36,
              height: 36,
              alignment: Alignment.center,
              // the chosen day's glass is drawn under the row and slides; a cell only marks today
              decoration: isSelected
                  ? null
                  : BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: isToday ? Border.all(color: scheme.primary.withValues(alpha: 0.5)) : null,
                    ),
              child: Text(
                '${day.day}',
                style: t.textTheme.bodyMedium?.copyWith(
                  color: textColor,
                  fontWeight: isSelected ? FontWeight.w700 : isToday ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The chosen day's pane of liquid glass: a primary tint brighter at the top left and a soft glow, no rim.
class _Glass extends StatelessWidget {
  const _Glass();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(Colors.white.withValues(alpha: 0.10), scheme.primary.withValues(alpha: 0.24)),
            scheme.primary.withValues(alpha: 0.08),
          ],
        ),
        boxShadow: [BoxShadow(color: scheme.primary.withValues(alpha: 0.18), blurRadius: 12, offset: const Offset(0, 4))],
      ),
    );
  }
}
