// Part of the voice ring port (see voice_ring.dart for its source and MIT license).
import 'dart:math' as m;

const tau = m.pi * 2;
double clamp01(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);
double hashNoise(double a, double b) {
  final h = m.sin(a * 12.9898 + b * 78.233) * 43758.5453;
  return h - h.floorToDouble();
}

double sinc(double a) => a < 1e-6 ? 1 : m.sin(a) / a;
