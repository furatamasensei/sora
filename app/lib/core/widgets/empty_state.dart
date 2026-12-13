import 'package:material_ui/material_ui.dart';

/// A page (or tab) with nothing in it: the icon in two soft rings, what is missing, and what to do about it.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.body});
  final IconData icon;
  final String title, body;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final c = t.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 72, 32, 32),
      // full width, so it centres even when the page gives it loose room (a Scaffold body, not a list)
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const SizedBox(width: double.infinity),
          Container(
            width: 112,
            height: 112,
            decoration: BoxDecoration(shape: BoxShape.circle, color: c.surfaceContainer),
            alignment: Alignment.center,
            child: Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(shape: BoxShape.circle, color: c.surfaceContainerHighest),
              child: Icon(icon, size: 32, color: c.primary),
            ),
          ),
          const SizedBox(height: 24),
          Text(title, style: t.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600), textAlign: TextAlign.center),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 300),
            child: Text(
              body,
              style: t.textTheme.bodyMedium?.copyWith(color: c.onSurfaceVariant, height: 1.45),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}
