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
  double _t = 0, _level = 0;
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
      final target = widget.level().clamp(0.0, 1.0);
      _level += (target - _level) * (1 - m.exp(-dt / (target > _level ? 0.06 : 0.35)));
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
    // one draw a frame: the colours sway by turning the hue a little (a full turn passed through greens the orb never
    // has, seen), brighter with the voice
    canvas.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      Offset.zero & size,
      Paint()
        ..filterQuality = FilterQuality.low
        ..colorFilter = ColorFilter.matrix(_hue(0.5 * m.sin(s._t * 0.7), (0.6 + 0.35 * l + 0.05 * breath).clamp(0.0, 1.0))),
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
