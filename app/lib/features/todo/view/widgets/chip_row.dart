import 'package:material_ui/material_ui.dart';

/// Chips on one line that shrink to fit instead of dropping to a second row or being cut at the card's edge.
class ChipRow extends StatelessWidget {
  const ChipRow({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    // scaleDown: natural size while it fits, smaller (never clipped) when the row is too wide
    child: FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: Row(
        children: [
          for (final c in children) Padding(padding: const EdgeInsetsDirectional.only(end: 6), child: c),
        ],
      ),
    ),
  );
}
