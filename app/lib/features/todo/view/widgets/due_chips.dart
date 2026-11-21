import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import 'tag_chip.dart';

/// A task's deadline as two small chips like the creator chip: the day ("3 hari lagi") and, when it has one,
/// the time. Urgent days take the amber/red of [dueColor]; a done task stays quiet.
class DueChips extends StatelessWidget {
  const DueChips({super.key, required this.due, required this.hasTime, this.done = false});
  final DateTime due;
  final bool hasTime;
  final bool done;

  static String _day(DateTime due) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final n = DateTime(due.year, due.month, due.day).difference(today).inDays;
    return switch (n) {
      0 => 'Hari ini',
      1 => 'Besok',
      -1 => 'Kemarin',
      > 1 => '$n hari lagi',
      _ => 'Lewat ${-n} hari',
    };
  }

  static String _time(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  Widget _chip(BuildContext context, IconData icon, String text, Color? color) {
    final scheme = Theme.of(context).colorScheme;
    final fg = color ?? scheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.fromLTRB(5, 2, 7, 2),
      decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: fg),
          const SizedBox(width: 3),
          Text(text, style: TextStyle(fontSize: 10, height: 1.2, color: fg, fontWeight: color == null ? null : FontWeight.w600)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final color = done ? null : dueColor(due);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _chip(context, TablerIcons.calendarEvent, _day(due), color),
        if (hasTime) ...[
          const SizedBox(width: 4),
          _chip(context, TablerIcons.clock, _time(due), color),
        ],
      ],
    );
  }
}
