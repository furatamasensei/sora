import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';

/// Rolling history of smoothed microphone loudness samples for a scrolling bar waveform.
class WaveformBuffer {
  WaveformBuffer({this.capacity = 64, this.sampleInterval = 0.06})
    : _bars = List.filled(capacity, 0.0);

  final int capacity;
  final double sampleInterval;
  final List<double> _bars;

  double _smooth = 0;
  double _accum = 0;
  double _phase = 0;

  /// Fractional scroll progress within the current sample slot (0..1).
  double get fraction => (_accum / sampleInterval).clamp(0.0, 1.0);

  /// Bar amplitudes from oldest (left) to newest (right), each in 0..1.
  List<double> get bars => _bars;

  /// Advances the envelope and shifts new samples in from the right.
  void step(double dt, double rawLevel) {
    final stepDt = dt.clamp(0.0, 0.1);
    final target = rawLevel.clamp(0.0, 1.0);
    final rate = target > _smooth ? 22.0 : 8.0;
    _smooth += (target - _smooth) * (1 - math.exp(-stepDt * rate));
    if (target == 0.0 && _smooth < 0.004) _smooth = 0.0;

    _phase += stepDt * 12;
    _accum += stepDt;
    while (_accum >= sampleInterval) {
      _accum -= sampleInterval;
      final sample = _smooth <= 0.015
          ? 0.0
          : (_smooth * (0.8 + 0.2 * (0.5 + 0.5 * math.sin(_phase * 1.7) * math.cos(_phase * 0.9)))).clamp(0.0, 1.0);
      _bars.setRange(0, capacity - 1, _bars, 1);
      _bars[capacity - 1] = sample;
    }
  }
}

/// Real-time scrolling sound wave driven by live microphone loudness (`level` 0..1).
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
  final _buffer = WaveformBuffer();
  final _frame = ValueNotifier<int>(0);
  Duration _prev = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((elapsed) {
      final dt = (elapsed - _prev).inMicroseconds / 1e6;
      _prev = elapsed;
      _buffer.step(dt, widget.level());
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
        child: CustomPaint(painter: _WaveformPainter(_buffer, _frame, c)),
      ),
    );
  }
}

class _WaveformPainter extends CustomPainter {
  _WaveformPainter(this.buffer, Listenable repaint, this.color) : super(repaint: repaint);

  final WaveformBuffer buffer;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    const barW = 3.0;
    const gap = 3.0;
    const pitch = barW + gap;
    final count = (size.width / pitch).floor().clamp(1, buffer.capacity);
    final startIdx = buffer.capacity - count;
    final shift = buffer.fraction * pitch;
    final cy = size.height / 2;
    final maxH = size.height * 0.72;
    const minH = 3.0;
    final fadeWidth = size.width * 0.12;
    final paint = Paint()..style = PaintingStyle.fill;

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (var i = 0; i <= count; i++) {
      final idx = startIdx + i - 1;
      if (idx < 0 || idx >= buffer.capacity) continue;
      final x = size.width - (count - 1 - i) * pitch - barW / 2 - shift;
      if (x < -barW || x > size.width + barW) continue;
      final distEdge = math.min(x, size.width - x);
      final edgeAlpha = fadeWidth > 0 ? (distEdge / fadeWidth).clamp(0.0, 1.0) : 1.0;
      final amp = buffer.bars[idx];
      final h = minH + amp * (maxH - minH);
      paint.color = color.withValues(alpha: (edgeAlpha * (0.32 + 0.68 * amp)).clamp(0.0, 1.0));
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(x, cy), width: barW, height: h), const Radius.circular(1.5)),
        paint,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WaveformPainter old) => old.color != color;
}
