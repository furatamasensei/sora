import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sora/app/flutter_material.dart';
import 'package:sora/ui/voice/voice_ring.dart';

/// The idle motion the painted frame was built from (the painter only draws from it).
IdleMotion motionOf(WidgetTester tester) =>
    (tester.widget<CustomPaint>(find.byType(CustomPaint)).painter as dynamic).idle as IdleMotion;

Widget orb({bool still = false, VoiceRingState state = VoiceRingState.idle, double Function()? level}) => MediaQuery(
  data: MediaQueryData(disableAnimations: still),
  child: Localizations(
    locale: const Locale('id'),
    delegates: flutterMaterialDelegates,
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: VoiceRing(state: state, level: level ?? () => 0, size: 200),
      ),
    ),
  ),
);

/// Pumps about [seconds] of idle orb in 100 ms frames (the ring clamps a frame's step at 0.1 s) and returns
/// the motion of every frame.
Future<List<IdleMotion>> sample(WidgetTester tester, {bool still = false, int seconds = 6}) async {
  await tester.pumpWidget(orb(still: still));
  final seen = <IdleMotion>[];
  for (var i = 0; i <= seconds * 10; i++) {
    if (i > 0) await tester.pump(const Duration(milliseconds: 100));
    final m = motionOf(tester);
    seen.add(
      IdleMotion()
        ..amount = m.amount
        ..clock = m.clock,
    );
  }
  return seen;
}

void main() {
  test('idle motion stays a few percent, and eases in and out', () {
    final m = IdleMotion();
    double maxRadius = 0, maxGlow = 0, maxTurn = 0;
    for (var i = 0; i < 70 * 60; i++) {
      m.step(1 / 60, idle: true, still: false);
      maxRadius = [maxRadius, m.radius.abs()].reduce((a, b) => a > b ? a : b);
      maxGlow = [maxGlow, m.glow.abs()].reduce((a, b) => a > b ? a : b);
      maxTurn = [maxTurn, m.turn.abs()].reduce((a, b) => a > b ? a : b);
    }
    expect(m.clock, closeTo(70, 1e-6));
    expect(m.amount, closeTo(1, 1e-6));
    expect(maxRadius, greaterThan(IdleMotion.radiusSwing * 0.999));
    expect(maxRadius, lessThanOrEqualTo(IdleMotion.radiusSwing));
    expect(maxGlow, greaterThan(IdleMotion.glowSwing * 0.999));
    expect(maxGlow, lessThanOrEqualTo(IdleMotion.glowSwing));
    expect(maxTurn, greaterThan(IdleMotion.turnSwing * 0.999));
    expect(maxTurn, lessThanOrEqualTo(IdleMotion.turnSwing));
    // leaving idle: the breath dies out over a second instead of jumping, and comes back when idle again
    for (var i = 0; i < 45; i++) {
      m.step(1 / 60, idle: false, still: false);
    }
    expect(m.amount, lessThan(0.15));
    expect(m.radius.abs(), lessThan(IdleMotion.radiusSwing * 0.15));
    for (var i = 0; i < 60; i++) {
      m.step(1 / 60, idle: true, still: false);
    }
    expect(m.amount, greaterThan(0.9));
  });

  testWidgets('the idle orb breathes until it settles, within its bounds', (tester) async {
    final seen = await sample(tester, seconds: 3);
    final radii = [for (final m in seen) m.radius];
    final turns = [for (final m in seen) m.turn];
    expect(radii.every((r) => r.abs() <= IdleMotion.radiusSwing + 1e-9), true);
    expect(turns.every((t) => t.abs() <= IdleMotion.turnSwing + 1e-9), true);
    // it really moves: a breath is 5.2 s, so the 3 s before it settles cross most of the swing
    double spread(List<double> v) => v.reduce((a, b) => a > b ? a : b) - v.reduce((a, b) => a < b ? a : b);
    expect(spread(radii), greaterThan(IdleMotion.radiusSwing));
    expect(turns.any((t) => t.abs() > IdleMotion.turnSwing * 0.3), true);
    // and never jumps: even across a 100 ms frame the swing moves by a fraction of itself
    for (var i = 1; i < seen.length; i++) {
      expect((radii[i] - radii[i - 1]).abs(), lessThan(IdleMotion.radiusSwing * 0.2));
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an idle, silent orb stops drawing; a state change or a voice wakes it', (tester) async {
    var level = 0.0;
    await tester.pumpWidget(orb(level: () => level));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.binding.hasScheduledFrame, true);
    for (var i = 0; i < 35; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.binding.hasScheduledFrame, false);
    // a voice (the level read while asleep) wakes it within a quarter second
    level = 0.5;
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.binding.hasScheduledFrame, true);
    // the voice stops: asleep again once it settles
    level = 0;
    for (var i = 0; i < 45; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.binding.hasScheduledFrame, false);
    // listening is never idle: it wakes and keeps drawing
    await tester.pumpWidget(orb(state: VoiceRingState.listening, level: () => level));
    for (var i = 0; i < 50; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.binding.hasScheduledFrame, true);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('disableAnimations leaves the idle orb still', (tester) async {
    final seen = await sample(tester, still: true, seconds: 3);
    expect(seen.every((m) => m.radius == 0 && m.glow == 0 && m.turn == 0), true);
    // the clock stays put too, so nothing creeps when the orb is looked at again
    expect(seen.every((m) => m.clock == 0), true);
    await tester.pumpWidget(const SizedBox());
  });
}
