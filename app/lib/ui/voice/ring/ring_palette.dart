// Part of the voice ring port (see voice_ring.dart for its source and MIT license).
import 'dart:math' as m;

import 'package:material_ui/material_ui.dart';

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
(List<Color>, List<double>) ringPalette({required bool dark}) {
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
