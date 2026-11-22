import 'package:material_ui/material_ui.dart';

/// The colours a tag can be given; fixed so they read on the app's dark and light surfaces.
const tagPalette = ['#E57373', '#FFB74D', '#FFD54F', '#81C784', '#4DD0E1', '#64B5F6', '#9575CD', '#F06292'];

/// A tag's colour from its saved `#RRGGBB`; grey for an unknown name (a tag deleted on another device).
Color tagColor(String? hex) {
  final v = int.tryParse((hex ?? '').replaceFirst('#', ''), radix: 16);
  return v == null || v > 0xFFFFFF ? Colors.grey : Color(0xFF000000 | v);
}

/// A due date's urgency: red on its day or after, amber within three days before, null (normal) later.
Color? dueColor(DateTime? due) {
  if (due == null) return null;
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(due.year, due.month, due.day);
  if (!day.isAfter(today)) return Colors.redAccent;
  return day.difference(today).inDays <= 3 ? Colors.amber : null;
}

/// A tag on a task: a coloured dot and its name, quiet enough to sit under the text.
class TagChip extends StatelessWidget {
  const TagChip(this.name, {super.key, this.color, this.selected = false});
  final String name;
  final String? color;

  /// Chosen (a filter option): a stronger wash of its colour and bold text.
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = tagColor(color);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(color: c.withValues(alpha: selected ? 0.45 : 0.16), borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 6, height: 6, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
          const SizedBox(width: 4),
          Text(
            name,
            style: TextStyle(
              fontSize: 11,
              color: selected ? Theme.of(context).colorScheme.onSurface : Theme.of(context).colorScheme.onSurfaceVariant,
              fontWeight: selected ? FontWeight.w600 : null,
            ),
          ),
        ],
      ),
    );
  }
}
