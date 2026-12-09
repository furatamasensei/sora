import 'dart:math' as m;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'ring/ring_palette.dart';

/// Light all around the screen's edges in the orb's colours, turning slowly and brightening with `level` (0..1, read
/// every frame): the assistant card's frame.
///
/// The glow is blurred and coloured once into a quarter-size image; each frame is one draw that turns its hue: blurring the full screen every
/// frame made the keyboard's slide-in stutter (raster p50 31 ms with it, 2.4 ms without, measured on the phone).
class EdgeGlow extends StatefulWidget {
  const EdgeGlow({super.key, required this.level, this.cornerRadius = 44});
  final double Function() level;
  final double cornerRadius;

  @override
  State<EdgeGlow> createState() => _EdgeGlowState();
}

class _EdgeGlowState extends State<EdgeGlow> with SingleTickerProviderStateMixin {
  static const int _samples = 72;

  late final Ticker _ticker;
  final _tick = ValueNotifier(0);
  double _t = 0, _level = 0, _colorPhase = 0, _wavePhase = 0;
  ui.Image? _mask;
  Size _maskSize = Size.zero;
  Size _geoSize = Size.zero;
  double _geoRadius = -1;
  List<Offset> _pts = const [];
  List<Offset> _normals = const [];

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
      _level += (target - _level) * (1 - m.exp(-dt / (target > _level ? 0.05 : 0.28)));
      _colorPhase += dt * (0.65 + 2.2 * _level);
      _wavePhase += dt * (2.0 + 4.5 * _level);
      _tick.value++;
    })..start();
  }

  void _ensureGeometry(Size size, double radius) {
    if (_geoSize == size && _geoRadius == radius && _pts.isNotEmpty) return;
    _geoSize = size;
    _geoRadius = radius;
    final w = size.width, h = size.height;
    final r = radius.clamp(0.0, m.min(w, h) * 0.5);
    final sx = m.max(0.0, w - 2 * r);
    final sy = m.max(0.0, h - 2 * r);
    final arc = 0.5 * m.pi * r;
    final total = 2 * sx + 2 * sy + 4 * arc;
    final pts = <Offset>[];
    final norms = <Offset>[];
    for (var i = 0; i < _samples; i++) {
      var d = total * i / _samples;
      if (d < sx) {
        pts.add(Offset(r + d, 0));
        norms.add(const Offset(0, 1));
      } else if ((d -= sx) < arc) {
        final a = -m.pi / 2 + (r > 0 ? d / r : 0);
        pts.add(Offset(w - r + r * m.cos(a), r + r * m.sin(a)));
        norms.add(Offset(-m.cos(a), -m.sin(a)));
      } else if ((d -= arc) < sy) {
        pts.add(Offset(w, r + d));
        norms.add(const Offset(-1, 0));
      } else if ((d -= sy) < arc) {
        final a = r > 0 ? d / r : 0.0;
        pts.add(Offset(w - r + r * m.cos(a), h - r + r * m.sin(a)));
        norms.add(Offset(-m.cos(a), -m.sin(a)));
      } else if ((d -= arc) < sx) {
        pts.add(Offset(w - r - d, h));
        norms.add(const Offset(0, -1));
      } else if ((d -= sx) < arc) {
        final a = m.pi / 2 + (r > 0 ? d / r : 0);
        pts.add(Offset(r + r * m.cos(a), h - r + r * m.sin(a)));
        norms.add(Offset(-m.cos(a), -m.sin(a)));
      } else if ((d -= arc) < sy) {
        pts.add(Offset(0, h - r - d));
        norms.add(const Offset(1, 0));
      } else {
        d -= sy;
        final a = m.pi + (r > 0 ? d / r : 0);
        pts.add(Offset(r + r * m.cos(a), r + r * m.sin(a)));
        norms.add(Offset(-m.cos(a), -m.sin(a)));
      }
    }
    _pts = pts;
    _normals = norms;
  }

  /// The glow, blurred and coloured once, at a quarter of the size (the blur leaves no detail a quarter-size image
  /// loses); each frame only turns its hue.
  ui.Image _imageFor(Size size, double radius) {
    if (_mask != null && _maskSize == size) return _mask!;
    _mask?.dispose();
    const q = 0.25;
    final rect = Offset.zero & size;
    final rec = ui.PictureRecorder();
    final c = Canvas(rec)..scale(q);
    final edge = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    final shader = SweepGradient(colors: _EdgePainter._palette.$1, stops: _EdgePainter._palette.$2).createShader(rect);
    for (final (width, blur, alpha) in const [(80.0, 32.0, 0.5), (26.0, 10.0, 0.8), (6.0, 1.5, 1.0)]) {
      c.drawRRect(
        edge,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..shader = shader
          ..color = Color.fromRGBO(255, 255, 255, alpha)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur),
      );
    }
    _maskSize = size;
    return _mask = rec.endRecording().toImageSync((size.width * q).ceil(), (size.height * q).ceil());
  }

  @override
  void dispose() {
    _ticker.dispose();
    _tick.dispose();
    _mask?.dispose();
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
    if (size.isEmpty) return;
    final img = s._imageFor(size, s.widget.cornerRadius);
    s._ensureGeometry(size, s.widget.cornerRadius);
    final l = s._level, breath = 0.5 + 0.5 * m.sin(s._t * 1.6);
    // 1/4-size pre-baked Gaussian outer ambient aura
    canvas.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      Offset.zero & size,
      Paint()
        ..filterQuality = FilterQuality.low
        ..colorFilter = ColorFilter.matrix(_hue(0.45 * m.sin(s._t * 0.7), (0.30 + 0.45 * l + 0.05 * breath).clamp(0.0, 1.0))),
    );

    final rect = Offset.zero & size;
    final outer = RRect.fromRectAndRadius(rect, Radius.circular(s.widget.cornerRadius));
    final shader = SweepGradient(
      colors: _palette.$1,
      stops: _palette.$2,
      transform: GradientRotation(s._colorPhase),
    ).createShader(rect);

    final pts = s._pts, norms = s._normals;
    final n = pts.length;
    final maxDepth = m.min(size.width, size.height) * 0.28;
    final base = 10.0 + 26.0 * l + 3.0 * m.sin(s._t * 2.0);
    final amp = 7.0 + 26.0 * l;
    final depths = List<double>.generate(n, (i) {
      final u = i / n;
      final w =
          0.50 * m.sin(2 * m.pi * (3 * u) - s._wavePhase * 1.15) +
          0.32 * m.sin(2 * m.pi * (5 * u) + s._wavePhase * 1.75) +
          0.18 * m.sin(2 * m.pi * (8 * u) - s._wavePhase * 2.55);
      return (base + amp * w).clamp(3.0, maxDepth);
    });

    for (final (scale, alpha) in [
      (1.50, 0.07 + 0.11 * l),
      (1.22, 0.11 + 0.15 * l),
      (0.96, 0.17 + 0.19 * l),
      (0.68, 0.26 + 0.24 * l),
      (0.36, 0.50 + 0.35 * l),
    ]) {
      final path = Path()
        ..fillType = PathFillType.evenOdd
        ..addRRect(outer);
      final inner = Path();
      Offset ptAt(int idx) {
        final k = idx % n;
        final d = depths[k] * scale;
        return pts[k] + norms[k] * d;
      }

      final first = ptAt(0), last = ptAt(n - 1);
      inner.moveTo((last.dx + first.dx) * 0.5, (last.dy + first.dy) * 0.5);
      for (var i = 0; i < n; i++) {
        final cur = ptAt(i), next = ptAt(i + 1);
        inner.quadraticBezierTo(cur.dx, cur.dy, (cur.dx + next.dx) * 0.5, (cur.dy + next.dy) * 0.5);
      }
      inner.close();
      path.addPath(inner, Offset.zero);
      canvas.drawPath(
        path,
        Paint()
          ..shader = shader
          ..color = Color.fromRGBO(255, 255, 255, alpha.clamp(0.0, 1.0)),
      );
    }

    canvas.drawRRect(
      outer,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0 + 3.0 * l
        ..shader = shader
        ..color = Color.fromRGBO(255, 255, 255, (0.75 + 0.25 * l).clamp(0.0, 1.0)),
    );
  }

  /// A hue rotation by `a` radians with opacity `alpha`.
  static List<double> _hue(double a, double alpha) {
    final c = m.cos(a), s = m.sin(a);
    return [
      0.213 + c * 0.787 - s * 0.213, 0.715 - c * 0.715 - s * 0.715, 0.072 - c * 0.072 + s * 0.928, 0, 0, //
      0.213 - c * 0.213 + s * 0.143, 0.715 + c * 0.285 + s * 0.140, 0.072 - c * 0.072 - s * 0.283, 0, 0, //
      0.213 - c * 0.213 - s * 0.787, 0.715 - c * 0.715 + s * 0.715, 0.072 + c * 0.928 + s * 0.072, 0, 0, //
      0, 0, 0, alpha, 0,
    ];
  }

  @override
  bool shouldRepaint(_EdgePainter old) => false;
}
