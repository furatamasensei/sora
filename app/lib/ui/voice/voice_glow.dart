// Voice glow: a Dart port of voice-glow by Jakub Antalik (MIT License,
// https://github.com/Jakubantalik/Libraries.dev, packages/voice-glow), from its iOS port: VoiceGlowEngine
// (driver), VoiceGlowLayers (layers and band), VoiceGlowStyle (the "standard" preset, light theme, colorful
// palette), VoiceGlowShaders.metal (shaders/voice_glow.frag). Left out: mood colours, the processing beam
// (motion stays at rest), the microphone analyser (the app passes a 0..1 level, as `level:` does on the web).
//
// MIT License — Copyright (c) 2026 Jakub Antalik. Permission is hereby granted, free of charge, to any
// person obtaining a copy of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights to use, copy, modify,
// merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to
// whom the Software is furnished to do so, subject to the following conditions: The above copyright
// notice and this permission notice shall be included in all copies or substantial portions of the
// Software. THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED.
import 'dart:math' as m;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

// ---- the "standard" type on the light theme (VoiceGeometry.resolve + themePreset(false)) ----
const _scale = 1.0, _glowSize = 1.0, _idle = 0.18, _reach = 1.8, _spread = 0.8, _flow = 48.0, _bend = 60.0;
const _bandStrength = 1.7, _bandWidth = 2.15, _bandPosition = 0.35, _bandCurve = 1.75, _bandSpread = 0.87;
const _bandSkew = 0.12, _bandOffset = -27.0, _bandTail = 0.59, _bandTailPosition = 0.67, _bandTailCurve = 2.4;
const _bandTailOverflow = 15.0, _bandAberration = 0.89, _glowWidth = 0.65, _glowHeight = 1.25;
const _lobeSpacing = 0.85, _rangeWidth = 0.75, _rangeHeight = 1.0, _softness = 1.07, _coreSize = 1.0;
const _coreLight = 1.8;
// theme (light)
const _strokeOpacity = 1.2, _innerOpacity = 0.85, _bloomOpacity = 0.5, _shadowA = 0.08;
const _saturation = 1.6, _brightness = 0.95, _hueRange = 40.0, _hueDuration = 8.5, _hueBase = 5.0, _strength = 0.8;
// options defaults
const _threshold = 0.015, _attack = 0.325, _release = 0.86;
const _ceilingHalfWidth = 170.0, _ceilingHeight = 64.0;

/// The seven lobes (x, w, h, band), pt for a ~350 pt host.
const _lobes = [
  (0.0, 74.0, 46.0, 0),
  (-36.0, 54.0, 40.0, 1),
  (36.0, 54.0, 40.0, 1),
  (-72.0, 48.0, 32.0, 2),
  (72.0, 48.0, 32.0, 2),
  (-108.0, 42.0, 26.0, 1),
  (108.0, 42.0, 26.0, 1),
];
const _palette = [
  (255.0, 201.0, 21.0),
  (126.0, 196.0, 255.0),
  (180.0, 40.0, 230.0),
  (235.0, 100.0, 160.0),
  (255.0, 176.0, 122.0),
  (154.0, 160.0, 255.0),
  (127.0, 217.0, 238.0),
];
// band colours (light): core, above, mid, below
const _bandCore = (197.0, 139.0, 255.0), _bandAbove = (255.0, 122.0, 182.0);
const _bandMid = (126.0, 196.0, 255.0), _bandBelow = (45.0, 255.0, 171.0);

List<double> _colorMatrix(double hueDegrees, double brightness, double saturation) {
  final rad = hueDegrees * m.pi / 180, c = m.cos(rad), s = m.sin(rad);
  final hue = [
    0.213 + c * 0.787 - s * 0.213,
    0.715 - c * 0.715 - s * 0.715,
    0.072 - c * 0.072 + s * 0.928,
    0.213 - c * 0.213 + s * 0.143,
    0.715 + c * 0.285 + s * 0.140,
    0.072 - c * 0.072 - s * 0.283,
    0.213 - c * 0.213 - s * 0.787,
    0.715 - c * 0.715 + s * 0.715,
    0.072 + c * 0.928 + s * 0.072,
  ].map((v) => v * brightness).toList();
  final sat = [
    0.213 + 0.787 * saturation,
    0.715 - 0.715 * saturation,
    0.072 - 0.072 * saturation,
    0.213 - 0.213 * saturation,
    0.715 + 0.285 * saturation,
    0.072 - 0.072 * saturation,
    0.213 - 0.213 * saturation,
    0.715 - 0.715 * saturation,
    0.072 + 0.928 * saturation,
  ];
  return [
    for (var row = 0; row < 3; row++)
      for (var col = 0; col < 3; col++)
        sat[row * 3] * hue[col] + sat[row * 3 + 1] * hue[3 + col] + sat[row * 3 + 2] * hue[6 + col],
  ];
}

List<double> _apply(List<double> mx, (double, double, double) c) {
  final r = c.$1 / 255, g = c.$2 / 255, b = c.$3 / 255;
  double cl(double v) => v.clamp(0.0, 1.0);
  return [
    cl(mx[0] * r + mx[1] * g + mx[2] * b),
    cl(mx[3] * r + mx[4] * g + mx[5] * b),
    cl(mx[6] * r + mx[7] * g + mx[8] * b),
  ];
}

/// One frame of driven values (VoiceGlowFrame).
class GlowFrame {
  double level = 0, presence = 0, glow = 0.4, h = 0.8, w = 1, lift = 0, bendA = 0;
  final lobeX = List.filled(7, 0.0), lobeL = List.filled(7, 1.0);
  final colors = List.filled(7, const [0.0, 0.0, 0.0]);
  List<double> matrix = const [1, 0, 0, 0, 1, 0, 0, 0, 1];
}

/// Port of VoiceGlowEngine (level input, motion at rest, no mood).
class GlowEngine {
  double _level = 0, _phase = 0, _t = 0, _presence = 0;
  final _bands = [0.0, 0.0, 0.0];

  static double shape(double raw, double threshold) {
    if (raw <= threshold) return 0;
    final t = (raw - threshold) / m.max(0.001, 1 - threshold);
    return ((1 - m.exp(-3 * t)) / (1 - m.exp(-3))).clamp(0.0, 1.0);
  }

  static double follow(double prev, double target, double dt, double attack, double release) {
    final tau = target > prev ? attack : release;
    return prev + (target - prev) * (1 - m.exp(-dt / m.max(0.001, tau)));
  }

  static double wrapX(double x, double span) {
    final half = span / 2;
    final mm = (x + half) % span;
    return (mm < 0 ? mm + span : mm) - half;
  }

  static double edgeEnvelope(double x, double span) {
    final t = x / (span / 2 + 4);
    return m.max(0, 1 - t * t);
  }

  bool get visible => _presence > 0.002;

  GlowFrame step(double dt, {required double level, required bool active}) {
    dt = dt.clamp(0.0, 0.05);
    _t += dt;
    final fade = dt / (active ? 0.6 : 0.5);
    _presence = active ? m.min(1, _presence + fade) : m.max(0, _presence - fade);
    final raw = level.clamp(0.0, 1.0);
    final rawBands = [raw, raw * (0.72 + 0.28 * m.sin(_t * 9.1)), raw * (0.6 + 0.4 * m.sin(_t * 13.7 + 2))];
    _level = follow(_level, shape(raw, _threshold), dt, _attack, _release);
    for (var b = 0; b < 3; b++) {
      _bands[b] = follow(_bands[b], shape(rawBands[b], _threshold * 0.6), dt, _attack, _release * 1.15);
    }
    final span = 36.0 * 7 * _lobeSpacing;
    // idle holds the breath's midpoint: a breathing glow while silent reads as a bug
    final eff = _level + (1 - _level) * _idle * 0.5;
    final f = GlowFrame()
      ..level = _level
      ..presence = _presence * _presence * (3 - 2 * _presence)
      ..glow = 0.15 + 0.85 * eff
      ..h = 0.5 + _reach * eff
      ..w = 0.85 + _spread * eff;
    _phase = ((_phase + _flow * eff * dt) % span + span) % span;
    f.lift = _bend * eff;
    f.bendA = m.min(1, f.lift / _bend);
    for (var i = 0; i < 7; i++) {
      final x = wrapX(_lobes[i].$1 * _lobeSpacing + _phase, span);
      f.lobeX[i] = x;
      f.lobeL[i] = (0.6 + 0.7 * _bands[_lobes[i].$4]) * edgeEnvelope(x, span);
    }
    final hue = -_hueRange + 2 * _hueRange * (1 - m.cos(2 * m.pi * _t / _hueDuration)) / 2;
    f.matrix = _colorMatrix(_hueBase + hue, _brightness, _saturation);
    for (var i = 0; i < 7; i++) {
      f.colors[i] = _apply(f.matrix, _palette[i]);
    }
    return f;
  }
}

/// The glow along the bottom edge of its box, rising with `level` while `active` (fades in 0.6 s, out 0.5 s).
class VoiceGlow extends StatefulWidget {
  const VoiceGlow({super.key, required this.level, required this.active, this.cornerRadius = 6});
  final double Function() level;
  final bool Function() active;
  final double cornerRadius;

  @override
  State<VoiceGlow> createState() => _VoiceGlowState();
}

class _VoiceGlowState extends State<VoiceGlow> with SingleTickerProviderStateMixin {
  static final _program = ui.FragmentProgram.fromAsset('shaders/voice_glow.frag');
  late final Ticker _ticker;
  final _engine = GlowEngine();
  final _tick = ValueNotifier<int>(0);
  GlowFrame? _frame;
  List<ui.FragmentShader>? _shaders;
  Duration _prev = Duration.zero;

  @override
  void initState() {
    super.initState();
    _program.then((p) {
      if (mounted) setState(() => _shaders = List.generate(4, (_) => p.fragmentShader()));
    });
    _ticker = createTicker((e) {
      final dt = (e - _prev).inMicroseconds / 1e6;
      _prev = e;
      final active = widget.active();
      _frame = _engine.step(dt, level: widget.level(), active: active);
      _tick.value++;
      // faded out: stop asking for frames (an idle ticker redraws every vsync); a rebuild restarts it
      if (!active && !_engine.visible) _ticker.stop();
    })..start();
  }

  @override
  void didUpdateWidget(VoiceGlow old) {
    super.didUpdateWidget(old);
    if (!_ticker.isActive && widget.active()) {
      _prev = Duration.zero;
      _ticker.start();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _tick.dispose();
    for (final s in _shaders ?? const <ui.FragmentShader>[]) {
      s.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _shaders == null ? const SizedBox.expand() : CustomPaint(size: Size.infinite, painter: _GlowPainter(this));
}

class _GlowPainter extends CustomPainter {
  _GlowPainter(this.s) : super(repaint: s._tick);
  final _VoiceGlowState s;

  @override
  void paint(Canvas canvas, Size size) {
    final f = s._frame;
    if (f == null || !s._engine.visible) return;
    final sh = s._shaders!;
    final radius = s.widget.cornerRadius;
    final W = size.width, H = size.height;
    final base = f.presence * f.glow * _strength;
    final fade = (70 * _softness).round().clamp(40, 95) / 100;
    final bloomFade = m.min(95, fade * 100 + 2) / 100;
    final beamX = W / 2;

    List<double> lobes(double alpha, double sw, double sh2, double y) => [
      for (var i = 0; i < 7; i++) ...[
        W / 2 + f.lobeX[i] * f.w,
        H + y,
        (_lobes[i].$2 * sw).roundToDouble() * f.w,
        (_lobes[i].$3 * sh2).roundToDouble() * f.h * f.lobeL[i],
        ...f.colors[i],
        alpha,
      ],
    ];
    List<double> edgeMask(double w, double h, double mid, double tail) => [
      beamX,
      H,
      w * _rangeWidth * f.w,
      h * _rangeHeight * f.h + f.lift,
      mid,
      tail,
    ];
    final ink = _apply(f.matrix, (0, 0, 0));
    final highlight = [beamX, H + 2, 40 * _coreSize * f.w, 30 * _coreSize * f.h, ...ink, 0.55, 0.35, 0.22, 0.70];
    final shadow = _apply(f.matrix, (0, 0, 0));

    void layer(
      ui.FragmentShader shader,
      int kind,
      List<double>? lb,
      List<double>? hi,
      List<double>? mask,
      double fadeStop,
      double opacity, {
      BlendMode blend = BlendMode.srcOver,
    }) {
      var i = 0;
      void put(double v) => shader.setFloat(i++, v);
      put(W);
      put(H);
      for (var k = 0; k < 56; k++) {
        put(lb != null && k < lb.length ? lb[k] : 0);
      }
      for (var k = 0; k < 11; k++) {
        put(hi != null ? hi[k] : 0);
      }
      for (var k = 0; k < 6; k++) {
        put(mask != null ? mask[k] : 0);
      }
      for (final v in [kind.toDouble(), radius, 1.0, fadeStop, 28 * _scale, 9 * _scale, ...shadow, _shadowA, opacity]) {
        put(v);
      }
      put(hi != null ? 1 : 0);
      put(mask != null ? 1 : 0);
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..shader = shader
          ..blendMode = blend,
      );
    }

    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)));
    // z1 · inner light, z2 · edge stroke
    layer(
      sh[0],
      1,
      lobes(0.46, _glowWidth * 0.9, _glowHeight * 0.9, 0),
      null,
      edgeMask(170, 64, 0.45, 0.3),
      fade,
      m.min(1, base * _innerOpacity),
    );
    layer(
      sh[1],
      0,
      lobes(1, _glowWidth, _glowHeight, 2),
      highlight,
      edgeMask(170, 64, 0.45, -1),
      fade,
      m.min(1, base * _strokeOpacity),
    );
    // z3 · bloom: blurred first, then masked (as CSS does)
    canvas.saveLayer(Offset.zero & size, Paint()..color = Color.fromRGBO(0, 0, 0, m.min(1, base * _bloomOpacity)));
    canvas.saveLayer(
      Offset.zero & size,
      Paint()
        ..imageFilter = ui.ImageFilter.blur(sigmaX: m.max(0.5, 10 * _glowSize), sigmaY: m.max(0.5, 10 * _glowSize)),
    );
    layer(sh[2], 2, lobes(0.7, _glowWidth * 1.15, _glowHeight * 1.5, 0), null, null, bloomFade, 1);
    canvas.restore();
    layer(sh[3], 3, null, null, edgeMask(200, 130, 0.35, -1), 1, 1, blend: BlendMode.dstIn);
    canvas.restore();
    // z4 · the band and the white epicentre wash
    _paintBand(canvas, size, f);
    canvas.restore();
  }

  static double _bell(double t, double p, double sigma, double skew) {
    final side = t < 0 ? 1 - skew : 1 + skew;
    final s = m.max(0.05, sigma * side);
    final v = m.exp(-m.pow(t.abs() / s, p));
    final tail = m.exp(-m.pow(1 / s, p));
    return m.max(0, (v - tail) / (1 - tail));
  }

  static double _tailLift(double dist, double edge, double lift, double position, double curve) {
    if (lift <= 0 || edge <= 0) return 0;
    final start = edge * position.clamp(0.0, 0.98);
    if (dist <= start) return 0;
    final u = m.min(1.0, (dist - start) / m.max(1, edge - start));
    return lift * m.pow(u, m.max(0.5, curve));
  }

  void _paintBand(Canvas canvas, Size size, GlowFrame f) {
    final cw = size.width, ch = size.height;
    final centre = cw / 2;
    final half = _ceilingHalfWidth * _rangeWidth * f.w;
    final apex = m.min(ch * 0.82 * m.min(1, _scale), (_ceilingHeight * _rangeHeight * f.h + f.lift) * _bandPosition);
    final base = ch - _bandOffset;
    const over = _bandTailOverflow;
    final x0 = -over, x1 = cw + over;
    final pts = <Offset>[
      for (var i = 0; i <= 56; i++)
        () {
          final x = x0 + (x1 - x0) * i / 56;
          final t = ((x - centre) / m.max(1, half)).clamp(-1.0, 1.0);
          final edge = (x < centre ? centre : cw - centre) + over;
          final y =
              _bell(t, _bandCurve, _bandSpread, _bandSkew) +
              _tailLift((x - centre).abs(), edge, _bandTail, _bandTailPosition, _bandTailCurve);
          return Offset(x, base - apex * y);
        }(),
    ];
    final presence = f.presence * _strength;

    // the band (drawBand)
    final alpha = m.min(1.0, 0.6 * _bandStrength * f.bendA) * presence;
    if (alpha >= 0.005) {
      final bw = _bandWidth * (1 + 0.35 * f.level);
      final split = _bandAberration * (0.35 + 0.65 * f.level);
      final dy = (4 + 12 * split) * _scale, dx = 4 * split * _scale;
      final a0 = 0.4 * alpha;
      final thickness = 14 * bw;
      const blur = 3.5 * _bandWidth / 2;
      const fadeStop = 0.015;
      Path path(double ox, double oy) => Path()..addPolygon([for (final p in pts) p.translate(ox, oy)], false);
      Shader shading(List<double> c, double a) {
        final col = Color.fromRGBO((c[0] * 255).round(), (c[1] * 255).round(), (c[2] * 255).round(), a.clamp(0.0, 1.0));
        return ui.Gradient.linear(
          Offset(pts.first.dx, 0),
          Offset(pts.last.dx, 0),
          [col.withValues(alpha: 0), col, col, col.withValues(alpha: 0)],
          [0, fadeStop, 1 - fadeStop, 1],
        );
      }

      void stroke(Canvas c, Path p, Shader s, double width) => c.drawPath(
        p,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = width
          ..shader = s,
      );
      List<double> rgb((double, double, double) c) => _apply(f.matrix, c);
      final core = rgb(_bandCore);
      // halo: wide and hazy, three times the ridge's blur
      canvas.saveLayer(null, Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: blur * 3, sigmaY: blur * 3));
      stroke(canvas, path(0, 0), shading(core, a0 * 0.3), thickness * 2.2);
      canvas.restore();
      // the ridge: stacked strokes of shrinking width; red above, blue below, faint green between
      const ramp = [(1.0, 0.16), (0.72, 0.2), (0.46, 0.26), (0.22, 0.34)];
      final ridges = [
        (rgb(_bandAbove), 1.0, dx, -dy),
        (rgb(_bandMid), 0.55, dx * 0.35, -dy * 0.35),
        (rgb(_bandBelow), 1.0, -dx, dy),
        (core, 0.9, 0.0, 0.0),
      ];
      canvas.saveLayer(null, Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur));
      for (final (col, a, ox, oy) in ridges) {
        final p = path(ox, oy);
        for (final (wm, am) in ramp) {
          stroke(canvas, p, shading(col, a0 * a * am), m.max(0.6, thickness * wm));
        }
      }
      canvas.restore();
    }

    // the epicentre wash (light theme): soft white at the source, under the band line
    final boost = (_coreLight - 1).clamp(0.0, 2.0);
    final b1 = m.min(1.0, boost), b2 = m.max(0.0, boost - 1);
    final grow = 1 + 0.3 * boost;
    final solid = (45 * b1 + 27 * b2) / 100;
    final midStop = (40 + 25 * b1 + 15 * b2) / 100;
    final midAlpha = m.min(1.0, 0.55 + 0.35 * b1 + 0.1 * b2);
    final endStop = (72 + 14 * b1 + 8 * b2) / 100;
    final opacity = f.presence * m.min(1.0, f.glow * m.min(1, _coreLight) * (1.6 + 1.4 * boost));
    final rx = 120 * grow * _scale * f.w;
    final ry = 70 * grow * _scale * f.h + f.lift;
    if (opacity > 0.005 && rx > 0 && ry > 0) {
      final below = Path()..moveTo(pts.first.dx, ch + 40);
      for (final p in pts) {
        below.lineTo(p.dx, p.dy);
      }
      below
        ..lineTo(pts.last.dx, ch + 40)
        ..close();
      canvas.saveLayer(
        null,
        Paint()
          ..color = Color.fromRGBO(0, 0, 0, opacity.clamp(0.0, 1.0))
          ..imageFilter = ui.ImageFilter.blur(sigmaX: m.max(0.5, 8 * _glowSize), sigmaY: m.max(0.5, 8 * _glowSize)),
      );
      canvas.clipPath(below);
      canvas.translate(centre, ch);
      canvas.scale(1, ry / rx);
      canvas.drawCircle(
        Offset.zero,
        rx,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset.zero,
            rx,
            [
              const Color(0xFFFFFFFF),
              const Color(0xFFFFFFFF),
              Color.fromRGBO(255, 255, 255, midAlpha),
              const Color(0x00FFFFFF),
            ],
            [0, solid, midStop, endStop],
          ),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_GlowPainter old) => false;
}
