// Part of the voice ring port (see voice_ring.dart for its source and MIT license).
import 'dart:math' as m;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'idle_motion.dart';
import 'ring_math.dart';
import 'voice_follower.dart';

/// The skin field shared by the line types, its sphere average taken out (skinField). Its numbers are also
/// handed to the ring shader (shaders/voice_ring.frag `skin`), which evaluates the same field per pixel.
class _SkinField {
  _SkinField(this.aLobe, this.aFine, double T, {double radius = 1})
    : k = 1 / m.max(0.05, radius),
      p1 = 0.9 * T,
      p2 = -0.7 * T + 1.3,
      p3 = 2.1 * T,
      p4 = -1.6 * T {
    final lobe1 = m.sqrt(2.1 * 2.1 + 1.3 * 1.3), lobe2 = m.sqrt(1.9 * 1.9 + 1.7 * 1.7);
    final fineDiff = m.sqrt(m.pow(4.3 - 2.9, 2) + 3.7 * 3.7 + 3.1 * 3.1);
    final fineSum = m.sqrt(m.pow(4.3 + 2.9, 2) + 3.7 * 3.7 + 3.1 * 3.1);
    mean =
        aLobe * (0.55 * m.sin(p1) * sinc(lobe1 * k) + 0.45 * m.sin(p2) * sinc(lobe2 * k)) +
        aFine * 0.5 * (m.cos(p3 - p4) * sinc(fineDiff * k) - m.cos(p3 + p4) * sinc(fineSum * k));
  }
  final double aLobe, aFine, k, p1, p2, p3, p4;
  late final double mean;

  double call(double x0, double y0, double z0) {
    final x = x0 * k, y = y0 * k, z = z0 * k;
    return aLobe * (0.55 * m.sin(2.1 * x + 1.3 * y + p1) + 0.45 * m.sin(1.7 * z - 1.9 * y + p2)) +
        aFine * m.sin(4.3 * x - 3.1 * z + p3) * m.sin(3.7 * y + 2.9 * x + p4) -
        mean;
  }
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
    this.shade = const [],
  ]);
  final List<RingStroke> strokes;
  final double r, angle, intensity, halo, specR, specA, fringe, idle;

  /// 0 = ring, 1 = the shape; `breaks` = point indices where the shape's next stroke starts.
  final double morph;
  final Set<int> breaks;
  final Offset spec;

  /// What the ring shader needs to trace the same rings per pixel: the skin field (aLobe, aFine, p1..p4, k, its
  /// sphere mean), the bend's mean and first harmonic (mean, c1, s1), then per ring (ux, uz, vx, vy, vz, radius,
  /// alpha). Empty when the frame was made with points.
  final List<double> shade;
}

/// The ring geometry for one instant (auraFrame), centred in a `size` box. With a `shape` (from `sampleShape`,
/// as many points as the ring has segments) each ring is pulled toward it by `morph`, keeping its own wobble.
/// `idle` adds its slow breath to the radius and glow and its drift to the sweep, all zero unless idle.
RingFrame auraFrame(
  double size,
  double t,
  VoiceInput v, {
  (List<Offset>, Set<int>)? shape,
  double morph = 0,
  IdleMotion? idle,
  bool points = true,
}) {
  final half = size / 2;
  final l = v.level, lo = v.softBands[0], mid = v.softBands[1], hi = v.bands[2], T = v.drive, P = v.processing;
  final voice = 0.5 * l + 0.5 * v.soft;
  final R = half * 0.56 * (1 + 0.17 * v.soft) * (1 - 0.06 * P) * (1 + (idle?.radius ?? 0));
  const deform = 1.45;
  final field = _SkinField(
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
  final frames = <List<double>>[]; // each ring's plane: (ux, uz, vx, vy, vz); uy is 0
  var sum = 0.0;
  var count = 0;
  for (var k = 0; k < rings; k++) {
    final kd = k.toDouble();
    final odd = k % 2 == 1 ? 1.0 : -1.0;
    final spin = 0.16 * (0.5 + hashNoise(kd, 2.1)) * odd;
    final lean = m.max(
      0.02,
      spread * (0.2 + 0.8 * hashNoise(kd, 3.1)) + 0.03 * m.sin(t * 0.27 + kd * 1.3) + 0.08 * m.sin(T * 0.35 + kd * 1.7),
    );
    final dir = hashNoise(kd, 7.7) * tau + t * 0.05 * odd + T * spin;
    final nx = m.sin(lean) * m.cos(dir), ny = m.sin(lean) * m.sin(dir), nz = m.cos(lean);
    final ul = m.sqrt(nx * nx + nz * nz);
    final ux = nz / ul, uz = -nx / ul;
    final vx = ny * uz, vy = nz * ux - nx * uz, vz = -ny * ux;
    frames.add([ux, uz, vx, vy, vz]);
    rks.add(R * (1 + gap * (kd - (rings - 1) / 2)));
    final sl = m.sin(lean);
    // typed lists: a growable List<double> boxes every sample (it showed in the per-frame profile)
    final d = Float64List(2 * segs), f = Float64List(segs), a = Float64List(segs);
    for (var i = 0; i < segs; i++) {
      final th = i / segs * tau;
      final c = m.cos(th), s = m.sin(th);
      final x = ux * c + vx * s, y = vy * s, z = uz * c + vz * s;
      final fi = field(x, y, z);
      d[2 * i] = x;
      d[2 * i + 1] = y;
      f[i] = fi;
      sum += fi;
      count++;
      a[i] = 0.62 + 0.38 * clamp01((z / sl + 1) / 2);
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
  final shade = <double>[];
  if (!points) {
    shade.addAll([field.aLobe, field.aFine, field.p1, field.p2, field.p3, field.p4, field.k, field.mean, mean, c1, s1]);
  }
  for (var k = 0; k < rings; k++) {
    final pts = <Offset>[];
    if (!points) shade.addAll([...frames[k], rks[k], as[k].reduce((a, b) => a + b) / as[k].length]);
    for (var i = 0; points && i < fs[k].length; i++) {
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
    -m.pi / 2 - 0.35 + 0.5 * m.sin(t * 0.07) + 0.4 * m.sin(T * 0.2) + v.spin + (idle?.turn ?? 0),
    0.62 + 0.55 * voice + 0.5 * P + (idle?.glow ?? 0),
    0.5 * (1 + 0.6 * P),
    Offset(half + m.cos(specAt) * R, half + m.sin(specAt) * R),
    R * (0.5 + 0.25 * P),
    0.5 + 0.35 * voice + 0.4 * P,
    0.016 + 0.012 * voice,
    v.idle,
    shape == null ? 0 : morph,
    shape?.$2 ?? const {},
    shade,
  );
}

/// The ring's segment count at this size (auraFrame's), so a shape can be sampled to match.
int ringSegments(double size) => m.max(24, (140 * m.pow(m.min(1.4, m.max(0.2, size / 200)), 0.5)).round());
