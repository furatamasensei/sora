import 'package:flutter_test/flutter_test.dart';
import 'package:yui_companion/voice_glow.dart';

void main() {
  test('glow fades in while talking, rises with the level, fades out after', () {
    final e = GlowEngine();
    late GlowFrame f;
    for (var i = 0; i < 60; i++) {
      f = e.step(1 / 60, level: 0.7, active: true);
    }
    expect(f.presence, closeTo(1, 1e-9)); // full after the 0.6 s fade-in
    expect(f.h, greaterThan(1.2)); // reach: risen well above the resting 0.5
    for (final l in f.lobeL) {
      expect(l.isFinite && l >= 0, true);
    }
    for (var i = 0; i < 40; i++) {
      e.step(1 / 60, level: 0, active: false);
    }
    expect(e.visible, false); // gone after the 0.5 s fade-out
  });
}
