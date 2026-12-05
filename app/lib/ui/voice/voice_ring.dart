// Voice ring: a Dart port of the "ring" type of voice-ring by Jakub Antalik (MIT License,
// https://github.com/Jakubantalik/Libraries.dev, packages/voice-ring), from its iOS port: Aura.swift
// (geometry), LightPainter.swift (painter), VoiceFollower.swift (voice envelopes) and the ring preset in
// VoiceRing.swift. Same constants and maths. Left out: lean toward a direction, emotion colours, the edge
// refraction, the microphone analyser (the app passes a 0..1 level, as `level:` does on the web).
//
// MIT License — Copyright (c) 2026 Jakub Antalik. Permission is hereby granted, free of charge, to any
// person obtaining a copy of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights to use, copy, modify,
// merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to
// whom the Software is furnished to do so, subject to the following conditions: The above copyright
// notice and this permission notice shall be included in all copies or substantial portions of the
// Software. THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED.
import 'dart:async';
import 'dart:math' as m;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'package:sora/l10n/l10n.dart';
import 'package:sora/ui/voice/ring_shapes.dart';

import 'ring/idle_motion.dart';
import 'ring/ring_geometry.dart';
import 'ring/ring_math.dart';
import 'ring/ring_palette.dart';
import 'ring/voice_follower.dart';

export 'ring/idle_motion.dart' show IdleMotion;
export 'ring/ring_geometry.dart' show RingFrame, RingStroke, auraFrame, ringSegments;
export 'ring/voice_follower.dart' show VoiceFollower, VoiceInput;

enum VoiceRingState { idle, listening, speaking, processing }

/// The halo layer's resolution against the screen's.
const _haloScale = 0.25;

/// A ring is one closed loop; once mostly an icon, its strokes are drawn apart (no line jumping between them).
Path _outline(List<Offset> pts, RingFrame f) {
  if (f.morph < 0.6 || f.breaks.length < 2) return Path()..addPolygon(pts, true);
  final p = Path();
  for (var i = 0; i < pts.length; i++) {
    if (f.breaks.contains(i)) p.moveTo(pts[i].dx, pts[i].dy);
    // each stroke is a loop (closed, or walked out and back): its end joins its own start
    i + 1 == pts.length || f.breaks.contains(i + 1) ? p.close() : p.lineTo(pts[i + 1].dx, pts[i + 1].dy);
  }
  return p;
}

final _light = ringPalette(dark: false), _dark = ringPalette(dark: true);
final _lightPal = _floats(_light.$1), _darkPal = _floats(_dark.$1);
Float32List _floats(List<Color> c) => Float32List.fromList([
  for (final x in c) ...[x.r, x.g, x.b],
]);

/// The ring shader's program (shaders/voice_ring.frag), loaded once for every ring.
final ringProgram = ui.FragmentProgram.fromAsset('shaders/voice_ring.frag');

/// Draws a frame made with `points: false` in one shader pass: the same layers [paintRingPaths] strokes, traced
/// per pixel (no blur layers, no offscreen snapshot), so a ring costs about as much as a gradient fill.
void paintRingShader(
  Canvas canvas,
  Size size,
  RingFrame f,
  ui.FragmentShader sh, {
  required bool dark,
  required double dpr,
  required bool fullCore,
  @visibleForTesting double? haloSigma,
}) {
  final t = canvas.getTransform();
  final scale = dpr * m.sqrt((t[0] * t[5] - t[1] * t[4]).abs());
  final lw = f.strokes.isEmpty ? 1.0 : f.strokes.first.width;
  var i = 0;
  void put(double v) => sh.setFloat(i++, v);
  put(size.width);
  put(size.height);
  for (final v in [
    scale,
    dark ? 1.0 : 0.0,
    fullCore ? 1.0 : 0.0,
    f.r,
    f.angle,
    f.intensity,
    f.halo * f.intensity / m.max(1, f.strokes.length),
    f.intensity,
    f.spec.dx,
    f.spec.dy,
    f.specR,
    f.specA,
    f.fringe,
    lw,
    haloSigma ?? ringHaloSigma,
    ringCoreSigma,
  ]) {
    put(v);
  }
  for (final v in f.shade) {
    put(v);
  }
  for (final v in dark ? _darkPal : _lightPal) {
    put(v);
  }
  canvas.drawRect(Offset.zero & size, Paint()..shader = sh);
}

/// The halo layer's softness in the path painter, in ring units (fitted against it: sigma 6 matches best).
const ringHaloSigma = 6.0;

/// The core layer's softness in the path painter (its sigma-0.5 blur), in ring units.
const ringCoreSigma = 0.5;

class _RingPainter extends CustomPainter {
  _RingPainter(this.ring) : super(repaint: ring._frame);
  final _VoiceRingState ring;

  /// The idle life on screen; the painter draws from the frame it feeds (the idle test watches it).
  IdleMotion get idle => ring._idle;

  @override
  void paint(Canvas canvas, Size size) {
    final f = ring._last;
    if (f == null) return;
    final full = ring.widget.state == VoiceRingState.idle;
    final sh = ring._shader;
    if (sh != null && f.shade.isNotEmpty) {
      paintRingShader(canvas, size, f, sh, dark: ring._dark, dpr: ring._dpr, fullCore: full);
    } else {
      paintRingPaths(canvas, size, f, dark: ring._dark, dpr: ring._dpr, fullCore: full);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => false;
}

/// The library's own drawing: every ring stroked several times on blurred layers. Kept for shape morphs (an
/// icon's points can't be traced analytically) and the frames before the shader has loaded.
void paintRingPaths(
  Canvas canvas,
  Size size,
  RingFrame f, {
  required bool dark,
  required double dpr,
  required bool fullCore,
}) {
  {
    final (colors, stops) = dark ? _dark : _light;
    final centre = Offset(size.width / 2, size.height / 2);
    final spectrum = SweepGradient(
      colors: colors,
      stops: stops,
      transform: GradientRotation(f.angle),
    ).createShader(Rect.fromCircle(center: centre, radius: f.r));
    final paths = [for (final s in f.strokes) _outline(s.pts, f)];
    final n = m.max(1, f.strokes.length).toDouble();
    final I = f.intensity;
    final blend = dark ? BlendMode.plus : BlendMode.srcOver;

    void pass(Canvas c, Shader? shader, Color? color, double Function(double) width, double Function(double) alpha) {
      for (var i = 0; i < paths.length; i++) {
        final s = f.strokes[i];
        final a = clamp01(alpha(s.alpha));
        if (a <= 0) continue;
        final p = Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..blendMode = blend
          ..strokeWidth = width(s.width)
          ..color = (color ?? const Color(0xFF000000)).withValues(alpha: a);
        if (shader != null) p.shader = shader;
        c.drawPath(paths[i], p);
      }
    }

    // 1-2 · halo and bloom: wide faint strokes on their own softened layer, drawn at a quarter of the
    // resolution and scaled up. Full size these 42 wide translucent strokes cost ~10 ms of GPU a frame
    // (measured: 48-86 fps instead of 120); the sigma-6 blur leaves no detail a quarter-size layer loses.
    final px = dpr * _haloScale;
    final rec = ui.PictureRecorder();
    final hc = Canvas(rec)
      ..scale(px)
      ..saveLayer(Offset.zero & size, Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: 6, sigmaY: 6));
    // light theme: the library mutes halo (0.2) and bloom (0.6) and drops fringe and specular; the app keeps
    // them all for the glow of the dark look
    final haloK = f.halo * I / n;
    for (final (wk, ak) in const [(0.7, 0.045), (0.42, 0.075), (0.24, 0.11), (0.12, 0.16)]) {
      pass(hc, spectrum, null, (_) => f.r * wk, (_) => ak * haloK);
    }
    final bloomK = I;
    for (final (wk, ak) in const [(16.0, 0.05), (8.0, 0.11), (4.0, 0.2)]) {
      pass(hc, spectrum, null, (w) => w * wk, (a) => ak * bloomK * a);
    }
    hc.restore();
    final pic = rec.endRecording();
    final img = pic.toImageSync((size.width * px).ceil(), (size.height * px).ceil());
    canvas.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      Rect.fromLTWH(0, 0, img.width / px, img.height / px),
      Paint()..filterQuality = FilterQuality.medium,
    );
    img.dispose();
    pic.dispose();
    // 3 · chromatic fringes either side of each ring (dark substrates only)
    if (f.fringe > 0) {
      for (final (scale, color, ak) in [
        (1 + f.fringe, const Color(0xFF78E8D6), 0.16),
        (1 - f.fringe, const Color(0xFF4048FF), 0.22),
      ]) {
        canvas
          ..save()
          ..translate(centre.dx, centre.dy)
          ..scale(scale)
          ..translate(-centre.dx, -centre.dy);
        pass(canvas, null, color, (w) => w * 1.4 / scale, (a) => ak * I * a);
        canvas.restore();
      }
    }
    // 4 · the core of every ring, on a lightly blurred layer: drawn crisp it read coarse next to the
    // additive glow of the dark reference
    canvas.saveLayer(Offset.zero & size, Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: 0.5, sigmaY: 0.5));
    // idle: the core at full opacity (the app's choice; the library fades it with depth)
    final full = fullCore;
    pass(canvas, spectrum, null, (w) => w, (a) => full ? 1 : 0.7 * a * (0.75 + 0.25 * I));
    // 5 · specular hot spot (dark substrates only)
    // white-hot centre line: what additive light does on dark, drawn on light too
    pass(canvas, null, const Color(0xFFFFFFFF), (w) => w * 0.45, (a) => 0.55 * a);
    {
      final spec = RadialGradient(
        colors: const [Color(0xFFFFFFFF), Color(0x73FFFFFF), Color(0x00FFFFFF)],
        stops: const [0, 0.35, 1],
      ).createShader(Rect.fromCircle(center: f.spec, radius: f.specR));
      pass(canvas, spec, null, (w) => w * 2.2, (a) => f.specA * a);
    }
    canvas.restore();
  }
}

/// The voice ring. `level` is read every frame (0..1); idle and processing don't listen.
class VoiceRing extends StatefulWidget {
  const VoiceRing({super.key, required this.state, required this.level, this.size = 240, this.shape});
  final VoiceRingState state;
  final double Function() level;
  final double size;

  /// A `ringShapes` name to morph into (null = the ring). One shape changes straight into the next.
  final String? shape;

  @override
  State<VoiceRing> createState() => _VoiceRingState();
}

class _VoiceRingState extends State<VoiceRing> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _follower = VoiceFollower();
  final _idle = IdleMotion();
  bool _still = false; // the platform's reduce-motion setting
  // Bumped every frame; the painter listens, so animating repaints without rebuilding widgets.
  final _frame = ValueNotifier<int>(0);
  RingFrame? _last;
  bool _dark = false;
  double _dpr = 1;
  Duration _prev = Duration.zero;
  String? _shape; // the shape shown (kept while melting back into the ring)
  (List<Offset>, Set<int>)? _shapePts, _fromPts; // _fromPts: what a change of shape starts from
  double _morph = 0, _blend = 1;
  ui.FragmentShader? _shader;
  // Idle and silent this long (s), the ring holds its last frame and its ticker stops: drawn on forever it cost
  // 1.3 cores and 70 % of the GPU on a laptop (profiled). The voice envelopes (0.9 s release) are gone by then.
  static const _settle = 3.0;
  double _quiet = 0;
  Timer? _listen; // asleep: a 4 Hz look at the level, so a voice wakes the ring without a frame per vsync

  void _wake() {
    _listen?.cancel();
    _listen = null;
    _quiet = 0;
    if (_ticker.isActive) return;
    _prev = Duration.zero; // a restarted ticker counts from zero again
    _ticker.start();
  }

  void _sleep() {
    _ticker.stop();
    _listen = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (widget.level() >= 0.01) _wake();
    });
  }

  /// The outline on screen right now: mid-change, part the old shape and part the new.
  (List<Offset>, Set<int>)? _outlineNow() {
    final to = _shapePts, from = _fromPts;
    if (to == null || from == null || _blend >= 1) return to;
    final b = Curves.easeInOut.transform(_blend);
    return ([for (var i = 0; i < to.$1.length; i++) Offset.lerp(from.$1[i], to.$1[i], b)!], b < 0.5 ? from.$2 : to.$2);
  }

  @override
  void initState() {
    super.initState();
    ringProgram.then((p) {
      if (!mounted) return;
      _shader = p.fragmentShader();
      _wake(); // redraw with the shader, even if the ring already went to sleep
    });
    _ticker = createTicker((e) {
      final dt = ((e - _prev).inMicroseconds / 1e6).clamp(0.0, 0.1);
      _prev = e;
      final s = widget.state;
      // Unlike the library, every state hears: a voice (the user's, or the reply playing) pulses the ring
      // even while it waits or thinks.
      final level = widget.level();
      _follower.readLevel(level);
      final v = _follower.step(dt, processing: s == VoiceRingState.processing, waiting: s == VoiceRingState.idle);
      _idle.step(dt, idle: s == VoiceRingState.idle, still: _still);
      final want = widget.shape;
      if (want != null && want != _shape) {
        // from the shape on screen (if any) straight to the new one
        _fromPts = _morph < 0.01 ? null : _outlineNow();
        _shape = want;
        _shapePts = sampleShape(want, ringSegments(widget.size));
        _blend = _fromPts == null ? 1 : 0;
      }
      final ease = 1 - m.exp(-dt * 7); // ~0.4 s
      _morph += ((want != null ? 1.0 : 0.0) - _morph) * ease;
      _blend += (1 - _blend) * ease;
      if (_blend > 0.999) _blend = 1;
      if (want == null && _morph < 0.01) _shape = _shapePts = _fromPts = null;
      _last = auraFrame(
        widget.size,
        _follower.t,
        v,
        shape: _outlineNow(),
        morph: Curves.easeInOut.transform(_morph),
        idle: _idle,
        // the shader traces plain rings; a shape (or no shader yet) needs the points
        points: _shader == null || _shapePts != null,
      );
      _frame.value++;
      final silent = s == VoiceRingState.idle && want == null && _shape == null && level < 0.01;
      _quiet = silent ? _quiet + dt : 0;
      if (_quiet > _settle) _sleep();
    })..start();
  }

  @override
  void didUpdateWidget(VoiceRing old) {
    super.didUpdateWidget(old);
    if (widget.state != old.state || widget.shape != old.shape || widget.size != old.size) _wake();
  }

  @override
  void dispose() {
    _shader?.dispose();
    _listen?.cancel();
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  }

  @override
  Widget build(BuildContext context) {
    _dark = Theme.of(context).brightness == Brightness.dark;
    _dpr = MediaQuery.devicePixelRatioOf(context);
    return Semantics(
      label: switch (widget.state) {
        VoiceRingState.idle => context.l10n.shellVoiceWaiting,
        VoiceRingState.listening => context.l10n.shellVoiceListening,
        VoiceRingState.speaking => context.l10n.shellVoiceSpeaking,
        VoiceRingState.processing => context.l10n.shellVoiceThinking,
      },
      child: SizedBox.square(
        dimension: widget.size,
        // its own layer: the ring repaints every frame, the text beside it shouldn't (it did, in the profile)
        child: RepaintBoundary(child: CustomPaint(painter: _RingPainter(this))),
      ),
    );
  }
}
