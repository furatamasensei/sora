import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';

/// A soft capsule in the middle that breathes slowly and swells with live microphone loudness (`level` 0..1).
class MicWaveform extends StatefulWidget {
  const MicWaveform({super.key, required this.level, this.color, this.height = 48});

  final double Function() level;
  final Color? color;
  final double height;

  @override
  State<MicWaveform> createState() => _MicWaveformState();
}

class _MicWaveformState extends State<MicWaveform> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _frame = ValueNotifier<int>(0);
  Duration _prev = Duration.zero;
  double _t = 0, _level = 0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((elapsed) {
      final dt = ((elapsed - _prev).inMicroseconds / 1e6).clamp(0.0, 0.1);
      _prev = elapsed;
      _t += dt;
      // rises fast, settles slowly
      final target = widget.level().clamp(0.0, 1.0);
      _level += (target - _level) * (1 - math.exp(-dt * (target > _level ? 18.0 : 4.0)));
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
    final c = widget.color ?? Theme.of(context).colorScheme.onSurfaceVariant;
    return Semantics(
      label: context.l10n.shellMicWave,
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: CustomPaint(painter: _BreathPainter(this, c)),
      ),
    );
  }
}

class _BreathPainter extends CustomPainter {
  _BreathPainter(this.s, this.color) : super(repaint: s._frame);

  final _MicWaveformState s;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final l = s._level, breath = 0.5 + 0.5 * math.sin(s._t * 1.6);
    final w = size.width * (0.16 + 0.06 * breath + 0.5 * l);
    final h = (6.0 + 4.0 * breath + size.height * 0.45 * l).clamp(4.0, size.height * 0.8);
    final rect = Rect.fromCenter(center: size.center(Offset.zero), width: w, height: h);
    final r = Radius.circular(h / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.inflate(4 + 4 * breath), r),
      Paint()
        ..color = color.withValues(alpha: 0.10 + 0.10 * breath + 0.25 * l)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );
    canvas.drawRRect(RRect.fromRectAndRadius(rect, r), Paint()..color = color.withValues(alpha: 0.35 + 0.15 * breath + 0.5 * l));
  }

  @override
  bool shouldRepaint(_BreathPainter old) => old.color != color;
}
