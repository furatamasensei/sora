import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:yui_companion/voice_ring.dart';

void main() {
  test('ring frame: 6 closed rings of finite points near the box', () {
    final f = VoiceFollower()..readLevel(0.6);
    late VoiceInput v;
    for (var i = 0; i < 60; i++) {
      v = f.step(1 / 60, processing: false);
    }
    final frame = auraFrame(240, f.t, v);
    expect(frame.strokes.length, 6);
    for (final s in frame.strokes) {
      expect(s.pts.length, 153); // 140 × (240/200)^0.5, as the preset scales it
      for (final p in s.pts) {
        expect(p.dx.isFinite && p.dy.isFinite, true);
        // the expressive tuning swells past the 240 box (unclipped), but stays near it
        expect(p.dx > -120 && p.dx < 360 && p.dy > -120 && p.dy < 360, true);
      }
    }
  });

  test('a voice raises the level; silence lets it settle back', () {
    final f = VoiceFollower()..readLevel(0.8);
    for (var i = 0; i < 30; i++) {
      f.step(1 / 60, processing: false);
    }
    final loud = f.out.level;
    f.readSilence();
    for (var i = 0; i < 180; i++) {
      f.step(1 / 60, processing: false);
    }
    expect(loud, greaterThan(0.5));
    expect(f.out.level, lessThan(0.15)); // only the idle breathing (≤ 0.1) is left
  });

  test('speaking: the drawn ring stays centred (no wandering)', () {
    final f = VoiceFollower();
    var lo = double.infinity, hi = -double.infinity, maxStep = 0.0;
    Offset? prev;
    for (var i = 0; i < 240; i++) {
      // TTS-like input: a new loudness every 50 ms between 0.2 and 0.45
      f.readLevel(0.2 + 0.25 * ((i ~/ 3) * 0.6180339 % 1));
      final v = f.step(1 / 60, processing: false);
      final frame = auraFrame(240, f.t, v);
      var minX = double.infinity, maxX = -double.infinity, minY = double.infinity, maxY = -double.infinity;
      for (final st in frame.strokes) {
        for (final p in st.pts) {
          if (p.dx < minX) minX = p.dx;
          if (p.dx > maxX) maxX = p.dx;
          if (p.dy < minY) minY = p.dy;
          if (p.dy > maxY) maxY = p.dy;
        }
      }
      final c = Offset((minX + maxX) / 2, (minY + maxY) / 2);
      if (i > 30) {
        lo = [lo, c.dx, c.dy].reduce((a, b) => a < b ? a : b);
        hi = [hi, c.dx, c.dy].reduce((a, b) => a > b ? a : b);
        if (prev != null) maxStep = [maxStep, (c - prev).distance].reduce((a, b) => a > b ? a : b);
      }
      prev = c;
    }
    // ignore: avoid_print
    print('speaking centre range ${lo.toStringAsFixed(2)}..${hi.toStringAsFixed(2)}, max step ${maxStep.toStringAsFixed(3)} px');
    // library tuning: 7.3 px; the app's amplified tuning (deform 2.6, rate 2, sensitivity 1, zoom 0.4) gave 18.2
    expect(hi - lo, lessThan(8));
  });

  test('silence holds the level still (no idle pulse)', () {
    final f = VoiceFollower()..readSilence();
    for (var i = 0; i < 60; i++) {
      f.step(1 / 60, processing: false);
    }
    final levels = <double>[];
    for (var i = 0; i < 600; i++) {
      levels.add(f.step(1 / 60, processing: false).level);
    }
    final spread = levels.reduce(m2) - levels.reduce((a, b) => a < b ? a : b);
    expect(spread, lessThan(1e-9));
  });
}

double m2(double a, double b) => a > b ? a : b;
