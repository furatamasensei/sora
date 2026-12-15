import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../app/theme.dart' show doneMark;
import '../../../../app/week_start_cubit.dart';
import '../../../meds/data/med_days.dart' show DayMark;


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
const _rowHeight = 80.0;

/// A day's square fills its seventh of the strip less this gap, holding its weekday and its date: the square, the
/// ripple and the tap area share it.
const _gap = 4.0;

/// The seven days keep the page's side margin; what lies beyond it shows a part of the next day.
const _inset = 12.0;
const _cellHeight = 76.0;

/// The widest a day's slot gets before more days join the strip.
const _targetSlot = 56.0;

/// A strip of seven days that scrolls a day at a time: the agenda is about this week, so it has no month title, view or
/// picker.
class CalendarGrid extends StatefulWidget {
  const CalendarGrid({
    super.key,
    required this.focusedDate,
    required this.selectedDate,
    required this.onSelectDate,
    required this.onChangeFocused,
    this.today,
    this.days,
    this.busyOn,
    this.markOn,
  });

  /// Whether a day has anything on it: its square is card gray, the others a fainter gray.
  final bool Function(DateTime day)? busyOn;

  /// What a day shows instead of its number: a green check once its doses are all taken, a red mark for a past day
  /// left with one open (the Obat page); nothing anywhere else.
  final DayMark? Function(DateTime day)? markOn;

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

class _CalendarGridState extends State<CalendarGrid> with SingleTickerProviderStateMixin {
  /// The first day in view, in day pages, fractions included: the strip is one long row of days, seven at a time.
  double? _start;

  /// Eases the strip to a whole day after the strip itself is dragged.
  late final AnimationController _settle = AnimationController.unbounded(vsync: this)..addListener(() => setState(() => _start = _settle.value));

  /// How many days [d] comes after the week's first day (0 is Sunday, as Material keeps it).
  static int _offset(DateTime d, int firstDay) => (d.weekday % 7 - firstDay + 7) % 7;

  /// The first day of the week holding [d], in the order the language and region put first.
  double _weekStart(DateTime d) =>
      (agendaDayPage(d) - _offset(d, context.read<WeekStartCubit>().state ?? MaterialLocalizations.of(context).firstDayOfWeekIndex))
          .toDouble();

  @override
  void dispose() {
    _settle.dispose();
    super.dispose();
  }

  /// Where the chosen day is: the day pager's position while it moves, else the chosen day.
  double get _at {
    final days = widget.days;
    final live = days != null && days.hasClients && days.position.haveDimensions;
    return live ? days.page! : agendaDayPage(widget.selectedDate).toDouble();
  }

  void _drag(DragUpdateDetails d, double slot) {
    _settle.stop();
    setState(() => _start = _start! - d.delta.dx / slot);
  }

  void _dragEnd(DragEndDetails d, double slot) {
    // a fling carries on by its speed, then rests on a whole day
    final to = (_start! - (d.primaryVelocity ?? 0) / slot * 0.25).roundToDouble();
    _settle.value = _start!;
    _settle.animateTo(to, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
    widget.onChangeFocused(agendaPageDay(to.toInt()));
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.today ?? DateTime.now();
    final todayDay = DateTime(now.year, now.month, now.day);

    return Padding(
      // edge to edge: the days just before and after the visible ones peek in at the sides
      padding: const EdgeInsets.fromLTRB(0, 4, 0, 8),
      child: SizedBox(
        height: _rowHeight,
        child: LayoutBuilder(
          builder: (context, box) {
            // wider screens show more days instead of stretching the seven into ovals
            final visible = math.max(7, ((box.maxWidth - 2 * _inset) / _targetSlot).floor());
            final slot = (box.maxWidth - 2 * _inset) / visible;
            final cellW = (slot - _gap).clamp(0.0, _cellHeight);
            final pad = (slot - _gap - cellW) / 2;
            final x0 = _inset + _gap / 2 + pad;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragUpdate: (d) => _drag(d, slot),
              onHorizontalDragEnd: (d) => _dragEnd(d, slot),
              // the square sits where the day pager is, fractions included, so it moves with the finger; when it
              // reaches an end of the strip it pushes the row along one day at a time instead of turning a page
              child: ListenableBuilder(
                listenable: widget.days ?? const AlwaysStoppedAnimation(0),
                builder: (context, _) {
                  final at = _at;
                  var start = _start ?? _weekStart(widget.selectedDate);
                  if (at > start + 2 * visible - 1 || at < start - visible) {
                    start = _weekStart(agendaPageDay(at.round())); // a far jump
                  }
                  if (at > start + visible - 1) start = at - (visible - 1);
                  if (at < start) start = at;
                  _start = start;
                  final from = start.floor() - 1;
                  final last = from + visible + 1;
                  final scheme = Theme.of(context).colorScheme;
                  // the cards are drawn under the chosen day's square, which slides over them
                  final card = scheme.surfaceContainerHigh; // a step above the cards, so the card-coloured date circle shows on it
                  final faint = card.withValues(alpha: card.a * 0.45);
                  return ClipRect(
                    child: Stack(
                      children: [
                        for (var d = from; d <= last; d++)
                          Positioned(
                            left: (d - start) * slot + x0,
                            width: cellW,
                            top: 0,
                            bottom: 0,
                            child: Center(
                              child: Container(
                                width: double.infinity,
                                height: _cellHeight,
                                decoration: BoxDecoration(
                                  color: widget.busyOn?.call(agendaPageDay(d)) ?? false ? card : faint,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                            ),
                          ),
                        Positioned(
                          left: (at - start) * slot + x0,
                          width: cellW,
                          top: 0,
                          bottom: 0,
                          child: const Center(child: _Glass()),
                        ),
                        for (var d = from; d <= last; d++)
                          Positioned(
                            left: (d - start) * slot + x0,
                            width: cellW,
                            top: 0,
                            bottom: 0,
                            child: _DayCell(
                              day: agendaPageDay(d),
                              covered: (1 - (at - d).abs()).clamp(0.0, 1.0),
                              isToday: _sameDay(agendaPageDay(d), todayDay),
                              mark: widget.markOn?.call(agendaPageDay(d)),
                              onTap: () => widget.onSelectDate(agendaPageDay(d)),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }
}

bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.covered,
    required this.isToday,
    required this.onTap,
    this.mark,
  });

  final DateTime day;
  /// How much of the chosen day's square is under this number, 0 to 1.
  final double covered;
  final bool isToday;
  final DayMark? mark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;

    // the date sits in a round thumb, like a switch's: gray on the gray pill, light on the primary one
    final thumb = Color.lerp(t.cardTheme.color ?? scheme.surfaceContainerLow, scheme.onPrimary, covered)!;
    final textColor = Color.lerp(isToday ? scheme.primary : scheme.onSurface, scheme.primary, covered)!;
    // the dose marks keep their own colour: the chosen day's thumb is onPrimary, so fading to it hid them
    final markColor = mark == DayMark.done ? doneMark(scheme) : scheme.error;

    // the ripple is the square's size and shape, drawn where the square would sit
    return Center(
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: SizedBox(
          width: double.infinity,
          height: _cellHeight,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const SizedBox(height: 4),
              Text(
                _format('E', _locale(context)).format(day),
                style: t.textTheme.labelSmall?.copyWith(
                  color: Color.lerp(isToday ? scheme.primary : scheme.onSurfaceVariant, scheme.onPrimary, covered),
                  fontWeight: FontWeight.w600,
                ),
              ),
              // the thumb spans the pill less a 4 px rim, so the pill's sides run straight down to it
              // a wide pill (a computer window) or large text: the circle shrinks to the height left
              Flexible(
                child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: thumb,
                      shape: BoxShape.circle,
                      // a past day with a dose still open: a red ring around its number
                      border: mark == DayMark.missed ? Border.all(color: markColor, width: 1.5) : null,
                    ),
                    child: mark == DayMark.done
                        ? Icon(TablerIcons.check, size: 20, color: markColor)
                        : Text(
                            '${day.day}',
                            style: t.textTheme.bodyMedium?.copyWith(
                              color: mark == DayMark.missed ? markColor : textColor,
                              fontWeight: covered > 0.5 || mark == DayMark.missed
                                  ? FontWeight.w700
                                  : isToday
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                  ),
                ),
              ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The chosen day's square: flat primary.
class _Glass extends StatelessWidget {
  const _Glass();

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    height: _cellHeight,
    decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary, borderRadius: BorderRadius.circular(999)),
  );
}
