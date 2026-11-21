// Shapes the voice ring can morph into (onboarding: one per permission). Outlines are Tabler Icons'
// own SVG path data (MIT, tabler.io/icons) on their 24×24 grid, so they read like the icons elsewhere.
import 'dart:ui';

/// Tabler outlines by name.
const ringShapes = {
  'mic': 'M9 2m0 3a3 3 0 0 1 3 -3h0a3 3 0 0 1 3 3v5a3 3 0 0 1 -3 3h0a3 3 0 0 1 -3 -3zM5 10a7 7 0 0 0 14 0M8 21l8 0M12 17l0 4',
  'bluetooth': 'M7 8l10 8l-5 4l0 -16l5 4l-10 8',
  'location': 'M9 11a3 3 0 1 0 6 0a3 3 0 0 0 -6 0M17.657 16.657l-4.243 4.243a2 2 0 0 1 -2.827 0l-4.244 -4.243a8 8 0 1 1 11.314 0z',
  'notif': 'M10 5a2 2 0 1 1 4 0a7 7 0 0 1 4 6v3a4 4 0 0 0 2 3h-16a4 4 0 0 0 2 -3v-3a7 7 0 0 1 4 -6M9 17v1a3 3 0 0 0 6 0v-1',
  'notif_read': 'M8 9h8M8 13h6M18 4a3 3 0 0 1 3 3v8a3 3 0 0 1 -3 3h-5l-5 3v-3h-2a3 3 0 0 1 -3 -3v-8a3 3 0 0 1 3 -3h12z',
  'contacts':
      'M20 6v12a2 2 0 0 1 -2 2h-10a2 2 0 0 1 -2 -2v-12a2 2 0 0 1 2 -2h10a2 2 0 0 1 2 2zM10 16h6M11 11a2 2 0 1 0 4 0a2 2 0 1 0 -4 0M4 8h3M4 12h3M4 16h3',
  'phone': 'M5 4h4l2 5l-2.5 1.5a11 11 0 0 0 5 5l1.5 -2.5l5 2v4a2 2 0 0 1 -2 2a16 16 0 0 1 -15 -15a2 2 0 0 1 2 -2',
  'calendar':
      'M4 7a2 2 0 0 1 2 -2h12a2 2 0 0 1 2 2v12a2 2 0 0 1 -2 2h-12a2 2 0 0 1 -2 -2v-12zM16 3v4M8 3v4M4 11h16M11 15h1M12 15v3',
  'overlay': 'M3 7a2 2 0 0 1 2 -2h14a2 2 0 0 1 2 2v10a2 2 0 0 1 -2 2h-14a2 2 0 0 1 -2 -2zM6 8h.01M9 8h.01',
};

/// SVG path data → Path, for the commands Tabler uses (M L H V A Z, absolute and relative).
Path parseSvgPath(String d) {
  final tokens = RegExp(r'[MmLlHhVvAaZz]|-?(?:\d+\.?\d*|\.\d+)(?:e[-+]?\d+)?').allMatches(d).map((m) => m[0]!).toList();
  final p = Path();
  var i = 0;
  var cmd = '';
  var cur = Offset.zero, start = Offset.zero;
  double n() => double.parse(tokens[i++]);
  while (i < tokens.length) {
    if (RegExp('[A-Za-z]').hasMatch(tokens[i])) cmd = tokens[i++];
    final rel = cmd == cmd.toLowerCase();
    final base = rel ? cur : Offset.zero;
    switch (cmd.toUpperCase()) {
      case 'M':
        cur = start = base + Offset(n(), n());
        p.moveTo(cur.dx, cur.dy);
        cmd = rel ? 'l' : 'L'; // further pairs after a move are lines
      case 'L':
        cur = base + Offset(n(), n());
        p.lineTo(cur.dx, cur.dy);
      case 'H':
        cur = Offset((rel ? cur.dx : 0) + n(), cur.dy);
        p.lineTo(cur.dx, cur.dy);
      case 'V':
        cur = Offset(cur.dx, (rel ? cur.dy : 0) + n());
        p.lineTo(cur.dx, cur.dy);
      case 'A':
        final (rx, ry, rot, large, sweep) = (n(), n(), n(), n() != 0, n() != 0);
        cur = base + Offset(n(), n());
        p.arcToPoint(cur, radius: Radius.elliptical(rx, ry), rotation: rot, largeArc: large, clockwise: sweep);
      case 'Z':
        p.close();
        cur = start;
      default:
        throw FormatException('SVG path: unsupported command $cmd');
    }
  }
  return p;
}

/// `n` points along the outline, centred and scaled to -1..1 (y down), plus the indices where a new stroke
/// starts. Open strokes are walked out and back, so every stroke is a closed loop like the ring's.
(List<Offset>, Set<int>) sampleShape(String name, int n) {
  final metrics = parseSvgPath(ringShapes[name]!).computeMetrics().where((m) => m.length > 0).toList();
  final walk = [for (final m in metrics) m.isClosed ? m.length : 2 * m.length];
  final total = walk.fold(0.0, (a, b) => a + b);
  final pts = <Offset>[];
  final breaks = <int>{};
  for (var j = 0; j < metrics.length; j++) {
    final count = j == metrics.length - 1 ? n - pts.length : (n * walk[j] / total).round().clamp(2, n);
    breaks.add(pts.length);
    final m = metrics[j];
    for (var i = 0; i < count && pts.length < n; i++) {
      var d = walk[j] * i / count;
      if (!m.isClosed && d > m.length) d = 2 * m.length - d; // the way back
      final at = m.getTangentForOffset(d)!.position;
      pts.add(Offset((at.dx - 12) / 12, (at.dy - 12) / 12));
    }
  }
  return (pts, breaks);
}
