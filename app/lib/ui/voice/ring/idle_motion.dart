// Part of the voice ring port (see voice_ring.dart for its source and MIT license).
import 'dart:math' as m;

import 'ring_math.dart';

/// The ring's life while idle: one slow breath and one much slower turn of the colour sweep, on two
/// incommensurate periods (5.2 s and 17.3 s) so the loop never lands on itself. Both are scaled by [amount],
/// which eases with the orb's state: leaving idle fades the motion out instead of cutting it.
class IdleMotion {
  static const breathPeriod = 5.2, driftPeriod = 17.3;

  /// The breath's full swing at [amount] 1: ±2 % of the radius and ±5 % of the ring's intensity.
  static const radiusSwing = 0.02, glowSwing = 0.05;

  /// The drift's full swing at [amount] 1, radians of the colour sweep.
  static const turnSwing = 0.45;

  /// 0..1, 1 while idle: eased on a ~0.4 s switch, so listening and speaking start with no jump.
  double amount = 0;

  /// Seconds of real time so far (not the ring's voice-driven pace).
  double clock = 0;

  /// ±[radiusSwing]: added to the radius.
  double get radius => amount * radiusSwing * _breath;

  /// ±[glowSwing]: added to the intensity.
  double get glow => amount * glowSwing * _breath;

  /// ±[turnSwing] radians: added to the sweep's angle.
  double get turn => amount * turnSwing * m.sin(tau * clock / driftPeriod);

  double get _breath => m.sin(tau * clock / breathPeriod);

  /// Advances by [dt]; `still` is the platform's reduce-motion setting, which stops it dead.
  void step(double dt, {required bool idle, required bool still}) {
    if (still) {
      amount = 0;
      return;
    }
    clock += dt;
    amount += ((idle ? 1 : 0) - amount) * (1 - m.exp(-dt / 0.35));
  }
}
