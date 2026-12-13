import 'package:material_ui/material_ui.dart';

/// A group of rows on one rounded surface, with an optional small label above it: the app's list look (Settings,
/// Search, Notifications).
class GroupCard extends StatelessWidget {
  const GroupCard({super.key, required this.children, this.label, this.icon});
  final List<Widget> children;
  final String? label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    final t = Theme.of(context);
    final muted = t.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (label != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(
                spacing: 6,
                children: [
                  if (icon != null) Icon(icon, size: 16, color: muted),
                  Expanded(
                    child: Text(label!, style: t.textTheme.labelMedium?.copyWith(color: muted)),
                  ),
                ],
              ),
            ),
          Material(
            color: t.colorScheme.surfaceContainerLow, // the cards' colour
            borderRadius: BorderRadius.circular(20),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (i, c) in children.indexed) ...[if (i > 0) Divider(height: 1, indent: 56, color: t.dividerColor), c],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
