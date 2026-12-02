import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../l10n/l10n.dart';
import '../../bloc/agenda_cubit.dart';

/// The current language, for intl's month, weekday and date names.
String _locale(BuildContext context) => Localizations.localeOf(context).toLanguageTag();

/// Month and year as the language writes them, e.g. "Desember 2026".
String agendaMonthYearLabel(BuildContext context, DateTime d) => DateFormat.yMMMM(_locale(context)).format(d);

/// Weekday and short date as the language writes them, e.g. "Rabu, 2 Des 2026".
String agendaFullDateLabel(BuildContext context, DateTime d) => DateFormat('EEEE, d MMM y', _locale(context)).format(d);

/// Short date as the language writes it, e.g. "2 Des 2026".
String agendaShortDateLabel(BuildContext context, DateTime d) => DateFormat('d MMM y', _locale(context)).format(d);

/// Hours and minutes as HH:mm.
String agendaTimeLabel(int hour, int minute) =>
    '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

/// Material 3 monthly grid / weekly strip calendar.
class CalendarGrid extends StatelessWidget {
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

  bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

  /// How many days [d] comes after the week's first day (0 is Sunday, as Material keeps it).
  static int _offset(DateTime d, int firstDay) => (d.weekday % 7 - firstDay + 7) % 7;

  void _step(int delta) {
    final next = view == AgendaCalendarView.month
        ? DateTime(focusedDate.year, focusedDate.month + delta, 1)
        : DateTime(focusedDate.year, focusedDate.month, focusedDate.day + (delta * 7));
    onChangeFocused(next);
  }

  List<List<DateTime>> _buildRows(int firstDay) {
    if (view == AgendaCalendarView.week) {
      final weekStart = DateTime(focusedDate.year, focusedDate.month, focusedDate.day - _offset(focusedDate, firstDay));
      return [
        [for (var i = 0; i < 7; i++) DateTime(weekStart.year, weekStart.month, weekStart.day + i)],
      ];
    }

    final firstOfMonth = DateTime(focusedDate.year, focusedDate.month, 1);
    final leadingDays = _offset(firstOfMonth, firstDay);
    final daysInMonth = DateTime(focusedDate.year, focusedDate.month + 1, 0).day;
    final totalCells = ((leadingDays + daysInMonth) / 7).ceil() * 7;
    final rows = <List<DateTime>>[];
    for (var rowStart = 0; rowStart < totalCells; rowStart += 7) {
      rows.add([
        for (var col = 0; col < 7; col++) DateTime(focusedDate.year, focusedDate.month, 1 - leadingDays + rowStart + col),
      ]);
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final l10n = context.l10n;
    final locale = _locale(context);
    // the week starts on the day the language and region put first (Sunday in the US, Monday in Brazil)
    final firstDay = MaterialLocalizations.of(context).firstDayOfWeekIndex;
    final now = today ?? DateTime.now();
    final todayDay = DateTime(now.year, now.month, now.day);
    final rows = _buildRows(firstDay);
    final prevTip = view == AgendaCalendarView.month ? l10n.agendaPrevMonth : l10n.agendaPrevWeek;
    final nextTip = view == AgendaCalendarView.month ? l10n.agendaNextMonth : l10n.agendaNextWeek;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: prevTip,
                icon: const Icon(TablerIcons.chevronLeft, size: 20),
                onPressed: () => _step(-1),
              ),
              Expanded(
                child: Text(
                  agendaMonthYearLabel(context, focusedDate),
                  textAlign: TextAlign.center,
                  style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              IconButton(
                tooltip: nextTip,
                icon: const Icon(TablerIcons.chevronRight, size: 20),
                onPressed: () => _step(1),
              ),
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
                      DateFormat.E(locale).format(DateTime(2024, 1, 7 + (firstDay + i) % 7)),
                      style: t.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragEnd: (details) {
              final v = details.primaryVelocity ?? 0;
              if (v < -150) _step(1);
              if (v > 150) _step(-1);
            },
            child: Column(
              children: [
                for (final row in rows)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        for (final day in row)
                          Expanded(
                            child: _DayCell(
                              day: day,
                              isSelected: _sameDay(day, selectedDate),
                              isToday: _sameDay(day, todayDay),
                              isOutsideMonth: view == AgendaCalendarView.month && day.month != focusedDate.month,
                              markers: markersFor(day),
                              onTap: () => onSelectDate(day),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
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
      textColor = scheme.primary;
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
