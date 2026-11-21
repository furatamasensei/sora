// Part of the voice ring port (see voice_ring.dart for its source and MIT license).
import 'dart:math' as m;

import 'ring_math.dart';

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
    return clamp01((1 - m.exp(-3 * x)) / (1 - m.exp(-3)));
  }

  static double _follow(double prev, double target, double dt, double attack, double release) {
    final tau = target > prev ? attack : release;
    return prev + (target - prev) * (1 - m.exp(-dt / m.max(0.001, tau)));
  }

  /// A plain level, with the bands given a little life.
  void readLevel(double level) {
    final raw = clamp01(level) * sensitivity;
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
    final home = (out.spin / tau - 1e-6).ceilToDouble() * tau;
    final settle = m.min(_settleMax, (home - out.spin) * 0.6);
    out.spin += dt * (_spinRate * rate * p + settle * (1 - p));
    return out;
  }
}

