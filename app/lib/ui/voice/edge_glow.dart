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
  late final Ticker _ticker;
  final _tick = ValueNotifier(0);
  double _t = 0, _level = 0, _colorPhase = 0;
  ui.Image? _mask;
  Size _maskSize = Size.zero;

  @override
  void initState() {
    super.initState();
    var prev = Duration.zero;
    _ticker = createTicker((e) {
      final dt = (e - prev).inMicroseconds / 1e6;
      prev = e;
      _t += dt;
      // rises fast, settles slowly, like the orb
      // sqrt lifts quiet speech (mic levels sit low) so the glow follows each word, and it lets go sooner
      final target = m.sqrt(widget.level().clamp(0.0, 1.0));
      _level += (target - _level) * (1 - m.exp(-dt / (target > _level ? 0.04 : 0.14)));
      _colorPhase += dt * (0.65 + 2.2 * _level);
      _tick.value++;
    })..start();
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

    // breathes in and out evenly all around, deeper with the voice
    final reach = (1.5 * (12.0 + 14.0 * breath + 10.0 * l)).clamp(4.0, m.min(size.width, size.height) * 0.42);
    // many thin overlapping rings so the fade has no visible steps (5 rings showed stripes); each is one cheap drawDRRect
    const rings = 32;
    final edgeAlpha = (0.55 + 0.44 * l).clamp(0.0, 0.99);
    final ringPaint = Paint()
      ..shader = shader
      ..color = Color.fromRGBO(255, 255, 255, 1 - m.pow(1 - edgeAlpha, 1 / rings).toDouble());
    for (var k = 1; k <= rings; k++) {
      final f = k / rings;
      final d = reach * f * f;
      // the inner corner grows rounder as it moves in (deflate shrank it to a point)
      canvas.drawDRRect(outer, RRect.fromRectAndRadius(rect.deflate(d), Radius.circular(s.widget.cornerRadius + d)), ringPaint);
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
