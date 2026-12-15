import 'package:material_ui/material_ui.dart';

/// The list / task / subtask trail next to the back button: ancestors are tappable, the current item is plain.
class Breadcrumb extends StatelessWidget {
  const Breadcrumb({super.key, required this.segments, required this.onTap});
  final List<String> segments;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < segments.length; i++) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Text('/', style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
              ),
            if (i == segments.length - 1)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Text(
                  segments[i],
                  maxLines: 1,
                  style: t.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
              )
            else
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => onTap(i),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                  child: Text(
                    segments[i],
                    maxLines: 1,
                    style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
