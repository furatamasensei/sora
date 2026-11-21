import 'package:material_ui/material_ui.dart';

/// The last log lines over the bottom of the home screen.
class LogOverlay extends StatelessWidget {
  const LogOverlay(this.lines, {super.key});
  final List<String> lines;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.72), borderRadius: BorderRadius.circular(8)),
      child: Text(
        lines.take(6).join('\n'),
        maxLines: 6,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontFamily: 'monospace', fontSize: 10, height: 1.35, color: Colors.white70),
      ),
    ),
  );
}
