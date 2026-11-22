import 'package:material_ui/material_ui.dart';

/// The one chip look under a task: icon and short text on a pill (date, time, attachment, "+ add").
class InfoChip extends StatelessWidget {
  const InfoChip({super.key, required this.icon, required this.text, this.color, this.maxTextWidth, this.selected = false});
  final IconData icon;
  final String text;

  /// An accent (an urgent deadline): icon and text take it, the text bold.
  final Color? color;

  /// Long names (files) are cut with an ellipsis.
  final double? maxTextWidth;

  /// Chosen (a filter option): the primary container fill.
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = color ?? (selected ? scheme.onPrimaryContainer : scheme.onSurfaceVariant);
    final label = Text(
      text,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 10, height: 1.2, color: fg, fontWeight: color == null ? null : FontWeight.w600),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(5, 2, 7, 2),
      decoration: BoxDecoration(color: selected ? scheme.primaryContainer : scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: fg),
          const SizedBox(width: 3),
          if (maxTextWidth == null) label else ConstrainedBox(constraints: BoxConstraints(maxWidth: maxTextWidth!), child: label),
        ],
      ),
    );
  }
}
