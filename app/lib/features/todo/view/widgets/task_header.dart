import 'package:material_ui/material_ui.dart';

/// The top of a task's or a list's page, Notion-like: round check box, the title large (struck through when done) and
/// its chips below.
class TaskHeader extends StatelessWidget {
  const TaskHeader({super.key, required this.title, required this.done, required this.onToggle, required this.chips});
  final String title;
  final bool done;

  /// Null disables the check box (a list with nothing in it).
  final VoidCallback? onToggle;
  final List<Widget> chips;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 16, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Checkbox(shape: const CircleBorder(), value: done, onChanged: onToggle == null ? null : (_) => onToggle!()),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    title,
                    style: theme.textTheme.headlineSmall?.copyWith(decoration: done ? TextDecoration.lineThrough : null),
                  ),
                ),
              ),
            ],
          ),
        ),
        // bottom 4 + the first row's top 4 = the 8 between task cards; the first row's tree line reaches up 4, so it
        // starts right under the chips instead of running into them
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Wrap(spacing: 6, runSpacing: 6, children: chips),
        ),
      ],
    );
  }
}
