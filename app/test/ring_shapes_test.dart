import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:yui_companion/ui/voice/ring_shapes.dart';

void main() {
  test('parses absolute, relative, H/V and arcs to the right bounds', () {
    expect(parseSvgPath('M7 8l10 8l-5 4l0 -16').getBounds(), const Rect.fromLTRB(7, 4, 17, 20));
    expect(parseSvgPath('M4 4h16v10H4z').getBounds(), const Rect.fromLTRB(4, 4, 20, 14));
    // a half circle of radius 7 under y = 10
    final arc = parseSvgPath('M5 10a7 7 0 0 0 14 0').getBounds();
    expect(arc.left, closeTo(5, 1e-3));
    expect(arc.bottom, closeTo(17, 1e-3));
  });

  test('every shape parses and samples to exactly n points inside -1..1, one break per stroke', () {
    for (final name in ringShapes.keys) {
      final (pts, breaks) = sampleShape(name, 140);
      expect(pts.length, 140, reason: name);
      expect(pts.every((p) => p.dx.abs() <= 1 && p.dy.abs() <= 1), isTrue, reason: name);
      expect(breaks.first, 0, reason: name);
    }
    expect(sampleShape('bluetooth', 140).$2, {0}); // one stroke
    expect(sampleShape('mic', 140).$2.length, 4); // body, cradle, base, stem
  });
}
