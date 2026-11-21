import 'package:material_ui/material_ui.dart';

/// A child row's tree line: a vertical line in the indent (x = [lineX]) from the row above, curving (rounded) into
/// the child card's left edge (x = [cardX]) at its middle; it goes on down unless this is the [last] child. `top` and
/// `bottom` are the row's padding around its card, so the curve meets the card's middle.
class TreeBranch extends StatelessWidget {
  const TreeBranch({
    super.key,
    required this.child,
    this.last = false,
    this.first = false,
    this.top = 4,
    this.bottom = 4,
    this.lineX = 28,
    this.cardX = 40,
  });
  final Widget child;
  final bool last, first;
  final double top, bottom, lineX, cardX;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _Branch(
      // half the outline colour over the page, made opaque: where strokes meet (the curve, the rows' joins) they
      // would otherwise add up to a darker spot
      color: Color.alphaBlend(Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.5), Theme.of(context).scaffoldBackgroundColor),
      last: last,
      // the first row reaches up through the list card's bottom margin to touch it
      from: first ? -4 : 0,
      top: top,
      bottom: bottom,
      lineX: lineX,
      cardX: cardX,
    ),
    child: child,
  );
}

class _Branch extends CustomPainter {
  _Branch({
    required this.color,
    required this.last,
    required this.from,
    required this.top,
    required this.bottom,
    required this.lineX,
    required this.cardX,
  });
  final Color color;
  final bool last;
  final double from, top, bottom, lineX, cardX;

  static const _radius = 8.0;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.butt; // rows join end to end: round caps would overlap there
    final cy = top + (size.height - top - bottom) / 2;
    final r = _radius.clamp(0.0, cardX - lineX);
    final path = Path()
      ..moveTo(lineX, from)
      ..lineTo(lineX, cy - r)
      ..arcToPoint(Offset(lineX + r, cy), radius: Radius.circular(r), clockwise: false)
      ..lineTo(cardX, cy);
    if (!last) {
      path
        ..moveTo(lineX, cy - r)
        ..lineTo(lineX, size.height);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_Branch old) =>
      old.color != color ||
      old.last != last ||
      old.from != from ||
      old.top != top ||
      old.bottom != bottom ||
      old.lineX != lineX ||
      old.cardX != cardX;
}
