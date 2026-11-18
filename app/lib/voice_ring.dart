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
import 'dart:math' as m;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'ring_shapes.dart';

enum VoiceRingState { idle, listening, speaking, processing }

const _tau = m.pi * 2;
double _clamp01(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);
double _hash(double a, double b) {
  final h = m.sin(a * 12.9898 + b * 78.233) * 43758.5453;
  return h - h.floorToDouble();
}

double _sinc(double a) => a < 1e-6 ? 1 : m.sin(a) / a;

/// The voice at one instant, shaped and smoothed (VoiceInput).
class VoiceInput {
  double level = 0, soft = 0, drive = 0, processing = 0, spin = 0;

  /// 1 while idle (eased): the app's tuning shrinks and dims the ring then, so states read at a glance.
  double idle = 0;
  final bands = [0.0, 0.0, 0.0];
  final softBands = [0.0, 0.0, 0.0];
}

/// Port of VoiceFollower (level source only): gate, saturation, attack/release, soft envelopes, idle
/// breathing, the calm waiting pace, processing's blend and turn.
class VoiceFollower {
  // Library values (the app's amplified tuning made the drawn ring wander 18 px at 1.6 px a frame while
  // speaking, measured, vs 7.3 px at 0.4 with these).
  static const _softAttack = 0.35, _softRelease = 0.9, _spinRate = 2.1, _settleMax = 0.3;
  // VoiceStyle defaults and the ring preset (speed 1.6, driveGain 2 × voiceSpeed 0.9, attack 0.06).
  static const sensitivity = 0.85, threshold = 0.04, attack = 0.06, release = 0.32, idle = 0.25, calm = 0.4;
  static const rate = 1.6, driveGain = 1.8;

  double clock = 0, t = 0;
  double _level = 0, _heard = 0, _proc = 0, _rawLevel = 0;
  final _bands = [0.0, 0.0, 0.0];
  final _rawBands = [0.0, 0.0, 0.0];
  final out = VoiceInput();

  static double _shape(double raw, double threshold) {
    if (raw <= threshold) return 0;
    final x = (raw - threshold) / m.max(0.001, 1 - threshold);
    return _clamp01((1 - m.exp(-3 * x)) / (1 - m.exp(-3)));
  }

  static double _follow(double prev, double target, double dt, double attack, double release) {
    final tau = target > prev ? attack : release;
    return prev + (target - prev) * (1 - m.exp(-dt / m.max(0.001, tau)));
  }

  /// A plain level, with the bands given a little life.
  void readLevel(double level) {
    final raw = _clamp01(level) * sensitivity;
    _rawLevel = raw;
    _rawBands[0] = raw;
    _rawBands[1] = raw * (0.72 + 0.28 * m.sin(clock * 2.3));
    _rawBands[2] = raw * (0.6 + 0.4 * m.sin(clock * 3.7 + 2));
  }

  void readSilence() {
    _rawLevel = 0;
    _rawBands.fillRange(0, 3, 0);
  }

  VoiceInput step(double dt, {required bool processing, bool waiting = false}) {
    _proc = _follow(_proc, processing ? 1 : 0, dt, 0.12, 0.2);
    out.idle = _follow(out.idle, waiting ? 1 : 0, dt, 0.15, 0.12);
    final p = _proc;
    final pace = calm + (1 - calm) * m.min(1, m.max(_heard * 2.5, p));
    clock += dt;
    t += dt * rate * pace * (1 + 0.5 * p);
    _level = _follow(_level, _shape(_rawLevel, threshold), dt, attack, release);
    _heard = _follow(_heard, _level, dt, _softAttack, _softRelease);
    for (var b = 0; b < 3; b++) {
      _bands[b] = _follow(_bands[b], _shape(_rawBands[b], threshold * 0.6), dt, attack, release * 1.15);
    }
    // idle holds the breath's midpoint: a breathing orb while silent reads as a bug
    final lift = idle * 0.5 * (1 - p);
    out.level = _level + (1 - _level) * lift;
    for (var b = 0; b < 3; b++) {
      out.bands[b] = _bands[b] + (1 - _bands[b]) * lift * 0.6;
    }
    out.soft = _follow(out.soft, out.level, dt, _softAttack, _softRelease);
    for (var b = 0; b < 3; b++) {
      out.softBands[b] = _follow(out.softBands[b], out.bands[b], dt, _softAttack, _softRelease);
    }
    out.drive += dt * rate * (pace + driveGain * _level + 1.3 * p);
    out.processing = p;
    final home = (out.spin / _tau - 1e-6).ceilToDouble() * _tau;
    final settle = m.min(_settleMax, (home - out.spin) * 0.6);
    out.spin += dt * (_spinRate * rate * p + settle * (1 - p));
    return out;
  }
}

/// The skin field shared by the line types, its sphere average taken out (skinField).
double Function(double, double, double) _skinField(double aLobe, double aFine, double T, {double radius = 1}) {
  final k = 1 / m.max(0.05, radius);
  final p1 = 0.9 * T, p2 = -0.7 * T + 1.3, p3 = 2.1 * T, p4 = -1.6 * T;
  final lobe1 = m.sqrt(2.1 * 2.1 + 1.3 * 1.3), lobe2 = m.sqrt(1.9 * 1.9 + 1.7 * 1.7);
  final fineDiff = m.sqrt(m.pow(4.3 - 2.9, 2) + 3.7 * 3.7 + 3.1 * 3.1);
  final fineSum = m.sqrt(m.pow(4.3 + 2.9, 2) + 3.7 * 3.7 + 3.1 * 3.1);
  final mean =
      aLobe * (0.55 * m.sin(p1) * _sinc(lobe1 * k) + 0.45 * m.sin(p2) * _sinc(lobe2 * k)) +
      aFine * 0.5 * (m.cos(p3 - p4) * _sinc(fineDiff * k) - m.cos(p3 + p4) * _sinc(fineSum * k));
  return (x0, y0, z0) {
    final x = x0 * k, y = y0 * k, z = z0 * k;
    return aLobe * (0.55 * m.sin(2.1 * x + 1.3 * y + p1) + 0.45 * m.sin(1.7 * z - 1.9 * y + p2)) +
        aFine * m.sin(4.3 * x - 3.1 * z + p3) * m.sin(3.7 * y + 2.9 * x + p4) -
        mean;
  };
}

class RingStroke {
  RingStroke(this.pts, this.alpha, this.width);
  final List<Offset> pts;
  final double alpha, width;
}

class RingFrame {
  RingFrame(
    this.strokes,
    this.r,
    this.angle,
    this.intensity,
    this.halo,
    this.spec,
    this.specR,
    this.specA,
    this.fringe,
    this.idle, [
    this.morph = 0,
    this.breaks = const {},
  ]);
  final List<RingStroke> strokes;
  final double r, angle, intensity, halo, specR, specA, fringe, idle;

  /// 0 = ring, 1 = the shape; `breaks` = point indices where the shape's next stroke starts.
  final double morph;
  final Set<int> breaks;
  final Offset spec;
}

/// The ring geometry for one instant (auraFrame), centred in a `size` box. With a `shape` (from `sampleShape`,
/// as many points as the ring has segments) each ring is pulled toward it by `morph`, keeping its own wobble.
RingFrame auraFrame(double size, double t, VoiceInput v, {(List<Offset>, Set<int>)? shape, double morph = 0}) {
  final half = size / 2;
  final l = v.level, lo = v.softBands[0], mid = v.softBands[1], hi = v.bands[2], T = v.drive, P = v.processing;
  final voice = 0.5 * l + 0.5 * v.soft;
  final R = half * 0.56 * (1 + 0.17 * v.soft) * (1 - 0.06 * P);
  const deform = 1.45;
  final field = _skinField(
    0.02 + (0.14 * lo + 0.06 * l) * deform,
    0.01 + (0.07 * mid + 0.03 * hi) * deform,
    T,
    radius: 1.75,
  );
  final lw = m.max(0.6, 1.85 * m.pow(size / 200, 0.5));
  const rings = 6, spread = 0.91, gap = 0.02;
  // segs 140 scaled by (size / 200)^0.5, capped as the preset does
  final segs = ringSegments(size);

  final dirs = <List<double>>[], fs = <List<double>>[], as = <List<double>>[], rks = <double>[];
  var sum = 0.0;
  var count = 0;
  for (var k = 0; k < rings; k++) {
    final kd = k.toDouble();
    final odd = k % 2 == 1 ? 1.0 : -1.0;
    final spin = 0.16 * (0.5 + _hash(kd, 2.1)) * odd;
    final lean = m.max(
      0.02,
      spread * (0.2 + 0.8 * _hash(kd, 3.1)) + 0.03 * m.sin(t * 0.27 + kd * 1.3) + 0.08 * m.sin(T * 0.35 + kd * 1.7),
    );
    final dir = _hash(kd, 7.7) * _tau + t * 0.05 * odd + T * spin;
    final nx = m.sin(lean) * m.cos(dir), ny = m.sin(lean) * m.sin(dir), nz = m.cos(lean);
    final ul = m.sqrt(nx * nx + nz * nz);
    final ux = nz / ul, uz = -nx / ul;
    final vx = ny * uz, vy = nz * ux - nx * uz, vz = -ny * ux;
    rks.add(R * (1 + gap * (kd - (rings - 1) / 2)));
    final sl = m.sin(lean);
    final d = <double>[], f = <double>[], a = <double>[];
    for (var i = 0; i < segs; i++) {
      final th = i / segs * _tau;
      final c = m.cos(th), s = m.sin(th);
      final x = ux * c + vx * s, y = vy * s, z = uz * c + vz * s;
      final fi = field(x, y, z);
      d
        ..add(x)
        ..add(y);
      f.add(fi);
      sum += fi;
      count++;
      a.add(0.62 + 0.38 * _clamp01((z / sl + 1) / 2));
    }
    dirs.add(d);
    fs.add(f);
    as.add(a);
  }
  // take out the average (size) and the first harmonic (a slide): bends only
  final mean = count > 0 ? sum / count : 0.0;
  var c1 = 0.0, s1 = 0.0;
  for (var k = 0; k < rings; k++) {
    for (var i = 0; i < fs[k].length; i++) {
      final x = dirs[k][2 * i], y = dirs[k][2 * i + 1];
      final len = m.max(1e-9, m.sqrt(x * x + y * y));
      c1 += (fs[k][i] - mean) * (x / len);
      s1 += (fs[k][i] - mean) * (y / len);
    }
  }
  if (count > 0) {
    c1 = 2 * c1 / count;
    s1 = 2 * s1 / count;
  }
  final strokes = <RingStroke>[];
  for (var k = 0; k < rings; k++) {
    final pts = <Offset>[];
    for (var i = 0; i < fs[k].length; i++) {
      final x = dirs[k][2 * i], y = dirs[k][2 * i + 1];
      final len = m.max(1e-9, m.sqrt(x * x + y * y));
      final bend = 1 + fs[k][i] - mean - c1 * (x / len) - s1 * (y / len);
      final r = rks[k] * bend;
      final ring = Offset(half + x * r, half - y * r);
      // the icon fills about the ring's diameter; each ring keeps its own size, so the layers stay visible
      final icon = shape == null ? ring : Offset(half, half) + shape.$1[i] * (rks[k] * 1.35 * bend);
      pts.add(Offset.lerp(ring, icon, morph)!);
    }
    strokes.add(RingStroke(pts, as[k].reduce((a, b) => a + b) / as[k].length, lw));
  }
  final specAt = 2.3 + 0.25 * m.sin(t * 0.21) + 2 * v.spin;
  return RingFrame(
    strokes,
    R,
    -m.pi / 2 - 0.35 + 0.5 * m.sin(t * 0.07) + 0.4 * m.sin(T * 0.2) + v.spin,
    0.62 + 0.55 * voice + 0.5 * P,
    0.5 * (1 + 0.6 * P),
    Offset(half + m.cos(specAt) * R, half + m.sin(specAt) * R),
    R * (0.5 + 0.25 * P),
    0.5 + 0.35 * voice + 0.4 * P,
    0.016 + 0.012 * voice,
    v.idle,
    shape == null ? 0 : morph,
    shape?.$2 ?? const {},
  );
}

/// The ring's segment count at this size (auraFrame's), so a shape can be sampled to match.
int ringSegments(double size) => m.max(24, (140 * m.pow(m.min(1.4, m.max(0.2, size / 200)), 0.5)).round());

// ---- colour: the spectrum, smoothed through OKLab (smoothSpectrum) ----

const _stops = [
  [0.0, 255.0, 150.0, 90.0],
  [0.12, 255.0, 110.0, 120.0],
  [0.24, 255.0, 80.0, 170.0],
  [0.4, 190.0, 80.0, 255.0],
  [0.58, 90.0, 92.0, 255.0],
  [0.74, 60.0, 132.0, 255.0],
  [0.84, 170.0, 90.0, 255.0],
  [0.93, 240.0, 104.0, 165.0],
  [1.0, 255.0, 150.0, 90.0],
];

double _lin(double c) {
  final v = c / 255;
  return v <= 0.04045 ? v / 12.92 : m.pow((v + 0.055) / 1.055, 2.4).toDouble();
}

double _gam(double c) => 255 * (c <= 0.0031308 ? 12.92 * c : 1.055 * m.pow(m.max(0, c), 1 / 2.4) - 0.055);

double _cbrt(double x) => x < 0 ? -m.pow(-x, 1 / 3).toDouble() : m.pow(x, 1 / 3).toDouble();

List<double> _toLab(double r0, double g0, double b0) {
  final r = _lin(r0), g = _lin(g0), b = _lin(b0);
  final l = _cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
  final mm = _cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
  final s = _cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
  return [
    0.2104542553 * l + 0.793617785 * mm - 0.0040720468 * s,
    1.9779984951 * l - 2.428592205 * mm + 0.4505937099 * s,
    0.0259040371 * l + 0.7827717662 * mm - 0.808675766 * s,
  ];
}

List<double> _fromLab(List<double> v) {
  final l = m.pow(v[0] + 0.3963377774 * v[1] + 0.2158037573 * v[2], 3).toDouble();
  final mm = m.pow(v[0] - 0.1055613458 * v[1] - 0.0638541728 * v[2], 3).toDouble();
  final s = m.pow(v[0] - 0.0894841775 * v[1] - 1.291485548 * v[2], 3).toDouble();
  double c(double x) => _gam(x).clamp(0, 255).toDouble();
  return [
    c(4.0767416621 * l - 3.3077115913 * mm + 0.2309699292 * s),
    c(-1.2684380046 * l + 2.6097574011 * mm - 0.3413193965 * s),
    c(-0.0041960863 * l - 0.7034186147 * mm + 1.707614701 * s),
  ];
}

/// The ring's colours resampled every 10° along a smooth closed curve through the stops, in OKLab.
(List<Color>, List<double>) _palette({required bool dark}) {
  final ring = _stops.where((s) => s[0] < 1).toList();
  final n = ring.length;
  final lab = [for (final s in ring) _toLab(s[1], s[2], s[3])];
  int at(int i) => ((i % n) + n) % n;
  double pos(int i) => ring[at(i)][0] + (i / n).floor();
  List<double> slope(int i) {
    final d = pos(i + 1) - pos(i - 1);
    return [for (var c = 0; c < 3; c++) (lab[at(i + 1)][c] - lab[at(i - 1)][c]) / d];
  }

  final k = dark ? 1.0 : 0.95;
  final colors = <Color>[], stops = <double>[];
  const samples = 36;
  for (var j = 0; j <= samples; j++) {
    final u = j / samples;
    var i = -1;
    while (i < n - 1 && pos(i + 1) <= u) {
      i++;
    }
    final h = pos(i + 1) - pos(i);
    final t = (u - pos(i)) / h, t2 = t * t, t3 = t2 * t;
    final s0 = slope(i), s1 = slope(i + 1);
    final v = [
      for (var c = 0; c < 3; c++)
        (2 * t3 - 3 * t2 + 1) * lab[at(i)][c] +
            (t3 - 2 * t2 + t) * h * s0[c] +
            (-2 * t3 + 3 * t2) * lab[at(i + 1)][c] +
            (t3 - t2) * h * s1[c],
    ];
    final rgb = _fromLab(v);
    colors.add(Color.fromARGB(255, (rgb[0] * k).round(), (rgb[1] * k).round(), (rgb[2] * k).round()));
    stops.add(u);
  }
  return (colors, stops);
}

// ---- painter (paintLight) ----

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

class _RingPainter extends CustomPainter {
  _RingPainter(this.ring) : super(repaint: ring._frame);
  final _VoiceRingState ring;
  static final _light = _palette(dark: false), _dark = _palette(dark: true);

  @override
  void paint(Canvas canvas, Size size) {
    final f = ring._last;
    if (f == null) return;
    final dark = ring._dark;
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
        final a = _clamp01(alpha(s.alpha));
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
    final px = ring._dpr * _haloScale;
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
    final full = ring.widget.state == VoiceRingState.idle;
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

  @override
  bool shouldRepaint(_RingPainter old) => false;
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
  // Bumped every frame; the painter listens, so animating repaints without rebuilding widgets.
  final _frame = ValueNotifier<int>(0);
  RingFrame? _last;
  bool _dark = false;
  double _dpr = 1;
  Duration _prev = Duration.zero;
  String? _shape; // the shape shown (kept while melting back into the ring)
  (List<Offset>, Set<int>)? _shapePts, _fromPts; // _fromPts: what a change of shape starts from
  double _morph = 0, _blend = 1;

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
    _ticker = createTicker((e) {
      final dt = ((e - _prev).inMicroseconds / 1e6).clamp(0.0, 0.1);
      _prev = e;
      final s = widget.state;
      // Unlike the library, every state hears: a voice (the user's, or the reply playing) pulses the ring
      // even while it waits or thinks.
      _follower.readLevel(widget.level());
      final v = _follower.step(dt, processing: s == VoiceRingState.processing, waiting: s == VoiceRingState.idle);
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
      _last = auraFrame(widget.size, _follower.t, v, shape: _outlineNow(), morph: Curves.easeInOut.transform(_morph));
      _frame.value++;
    })..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _dark = Theme.of(context).brightness == Brightness.dark;
    _dpr = MediaQuery.devicePixelRatioOf(context);
    return Semantics(
      label: switch (widget.state) {
        VoiceRingState.idle => 'Menunggu',
        VoiceRingState.listening => 'Mendengarkan',
        VoiceRingState.speaking => 'Berbicara',
        VoiceRingState.processing => 'Berpikir',
      },
      child: SizedBox.square(
        dimension: widget.size,
        child: CustomPaint(painter: _RingPainter(this)),
      ),
    );
  }
}
