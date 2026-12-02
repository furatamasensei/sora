import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../l10n/l10n.dart';
import 'info_chip.dart';

import 'tag_chip.dart';

/// A task's deadline as two small chips like the creator chip: the day ("3 hari lagi") and, when it has one,
/// the time. Urgent days take the amber/red of [dueColor]; a done task stays quiet.
class DueChips extends StatelessWidget {
  const DueChips({super.key, required this.due, required this.hasTime, this.done = false, this.onDay, this.onTime, this.onLongPress});
  final DateTime due;
  final bool hasTime;
  final bool done;

  /// On a task's page: the date chip opens the date picker, the time chip the time picker; a long press clears.
  final VoidCallback? onDay, onTime, onLongPress;

  static String _day(BuildContext context, DateTime due) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final n = DateTime(due.year, due.month, due.day).difference(today).inDays;
    final l10n = context.l10n;
    return switch (n) {
      0 => l10n.todoToday,
      1 => l10n.todoTomorrow,
      -1 => l10n.todoYesterday,
      > 1 => l10n.todoInDays(n),
      _ => l10n.todoDaysAgo(-n),
    };
  }

  static String _time(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  Widget _tappable(Widget chip, VoidCallback? onTap) =>
      onTap == null && onLongPress == null ? chip : GestureDetector(onTap: onTap, onLongPress: onLongPress, child: chip);

  Widget _chip(BuildContext context, IconData icon, String text, Color? color) => InfoChip(icon: icon, text: text, color: color);

  @override
  Widget build(BuildContext context) {
    final color = done ? null : dueColor(due);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _tappable(_chip(context, TablerIcons.calendarEvent, _day(context, due), color), onDay),
        if (hasTime) ...[
          const SizedBox(width: 4),
          _tappable(_chip(context, TablerIcons.clock, _time(due), color), onTime),
        ],
      ],
    );
  }
}
