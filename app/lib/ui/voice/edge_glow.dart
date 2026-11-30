import 'dart:math' as m;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'ring/ring_palette.dart';

/// Light all around the screen's edges in the orb's colours, turning slowly and swelling with `level` (0..1, read
/// every frame): the assistant card's frame.
class EdgeGlow extends StatefulWidget {
  const EdgeGlow({super.key, required this.level, this.cornerRadius = 44});
  final double Function() level;
  final double cornerRadius;

  @override
  State<EdgeGlow> createState() => _EdgeGlowState();
}

class _EdgeGlowState extends State<EdgeGlow> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _tick = ValueNotifier(0);
  double _t = 0, _level = 0;

  @override
  void initState() {
    super.initState();
    var prev = Duration.zero;
    _ticker = createTicker((e) {
      final dt = (e - prev).inMicroseconds / 1e6;
      prev = e;
      _t += dt;
      // rises fast, settles slowly, like the orb
      final target = widget.level().clamp(0.0, 1.0);
      _level += (target - _level) * (1 - m.exp(-dt / (target > _level ? 0.06 : 0.35)));
      _tick.value++;
    })..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _tick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.infinite, painter: _EdgePainter(this));
}

class _EdgePainter extends CustomPainter {
  _EdgePainter(this.s) : super(repaint: s._tick);
  final _EdgeGlowState s;
  static final _palette = ringPalette(dark: true);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final edge = RRect.fromRectAndRadius(rect, Radius.circular(s.widget.cornerRadius));
    final shader = SweepGradient(
      colors: _palette.$1,
      stops: _palette.$2,
      transform: GradientRotation(s._t * 0.6),
    ).createShader(rect);
    final l = s._level, breath = 0.5 + 0.5 * m.sin(s._t * 1.6);
    // wide soft haze, then a brighter band, then the thin hot rim on the edge itself
    for (final (width, blur, alpha) in [
      (70.0 + 90 * l, 40.0 + 30 * l, 0.30 + 0.35 * l + 0.05 * breath),
      (22.0 + 30 * l, 12.0 + 8 * l, 0.55 + 0.35 * l),
      (5.0 + 4 * l, 2.0, 0.9),
    ]) {
      canvas.drawRRect(
        edge,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..shader = shader
          ..color = Color.fromRGBO(255, 255, 255, alpha.clamp(0.0, 1.0))
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur)
          ..blendMode = ui.BlendMode.srcOver,
      );
    }
  }

  @override
  bool shouldRepaint(_EdgePainter old) => false;
}
