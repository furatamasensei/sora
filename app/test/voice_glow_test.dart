import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yui_companion/ui/voice/voice_glow.dart';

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

  test('glow holds still while active and silent (no idle pulse)', () {
    final e = GlowEngine();
    for (var i = 0; i < 60; i++) {
      e.step(1 / 60, level: 0, active: true);
    }
    final hs = <double>[], glows = <double>[];
    for (var i = 0; i < 600; i++) {
      final f = e.step(1 / 60, level: 0, active: true);
      hs.add(f.h);
      glows.add(f.glow);
    }
    double spread(List<double> v) => v.reduce((a, b) => a > b ? a : b) - v.reduce((a, b) => a < b ? a : b);
    expect(spread(hs), lessThan(1e-9));
    expect(spread(glows), lessThan(1e-9));
  });

  testWidgets('faded out: the glow stops asking for frames, becoming active wakes it', (t) async {
    var on = false;
    Widget glow() => VoiceGlow(level: () => 0, active: () => on);
    await t.pumpWidget(glow());
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(t.binding.hasScheduledFrame, false);
    on = true;
    await t.pumpWidget(glow());
    expect(t.binding.hasScheduledFrame, true);
    await t.pumpWidget(const SizedBox());
  });
}
