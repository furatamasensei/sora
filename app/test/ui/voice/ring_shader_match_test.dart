import 'dart:io';
import 'dart:math' as m;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sora/ui/voice/voice_ring.dart';

const _size = 240.0, _dpr = 2.0;

/// A frame after [seconds] of voice at [level] (processing when [thinking]); `points` for the path painter.
(RingFrame, RingFrame) frames({double level = 0, bool thinking = false, bool idle = false, double seconds = 2}) {
  final f = VoiceFollower(), motion = IdleMotion();
  late VoiceInput v;
  for (var i = 0; i < seconds * 60; i++) {
    level > 0 ? f.readLevel(level) : f.readSilence();
    v = f.step(1 / 60, processing: thinking, waiting: idle);
    motion.step(1 / 60, idle: idle, still: false);
  }
  return (auraFrame(_size, f.t, v, idle: motion), auraFrame(_size, f.t, v, idle: motion, points: false));
}

Future<ui.Image> render(void Function(Canvas) paint) async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec)..scale(_dpr);
  paint(c);
  final px = (_size * _dpr).round();
  return rec.endRecording().toImage(px, px);
}

/// Over a backdrop, as the screen shows it: mean and 99th percentile channel difference (0..255).
Future<(double, double)> diff(ui.Image a, ui.Image b, Color bg) async {
  final pa = (await a.toByteData())!.buffer.asUint8List(), pb = (await b.toByteData())!.buffer.asUint8List();
  final bgc = [bg.r * 255, bg.g * 255, bg.b * 255];
  final d = <double>[];
  for (var i = 0; i < pa.length; i += 4) {
    for (var c = 0; c < 3; c++) {
      final x = pa[i + c] + bgc[c] * (1 - pa[i + 3] / 255), y = pb[i + c] + bgc[c] * (1 - pb[i + 3] / 255);
      d.add((x - y).abs());
    }
  }
  final mean = d.reduce((x, y) => x + y) / d.length;
  d.sort();
  return (mean, d[(d.length * 0.99).floor()]);
}

Future<void> savePair(String name, ui.Image a, ui.Image b, Color bg) async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  final w = a.width.toDouble();
  c.drawRect(Rect.fromLTWH(0, 0, w * 2, w), Paint()..color = bg);
  c.drawImage(a, Offset.zero, Paint());
  c.drawImage(b, Offset(w, 0), Paint());
  final img = await rec.endRecording().toImage(a.width * 2, a.height);
  final png = await img.toByteData(format: ui.ImageByteFormat.png);
  final dir = Directory('build/ring_compare')..createSync(recursive: true);
  File('${dir.path}/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
}

void main() {
  testWidgets('the ring shader draws what the path painter draws', (tester) async {
    await tester.runAsync(() async {
      final sh = (await ringProgram).fragmentShader();
      final cases = {
        'idle_dark': (frames(idle: true, seconds: 3), true, true),
        'speaking_dark': (frames(level: 0.6), true, false),
        'thinking_dark': (frames(thinking: true), true, false),
        'idle_light': (frames(idle: true, seconds: 3), false, true),
        'speaking_light': (frames(level: 0.6), false, false),
      };
      for (final sigma in [ringHaloSigma]) {
        var worst = 0.0;
        for (final MapEntry(key: name, value: ((pathF, shadeF), dark, idle)) in cases.entries) {
          final bg = dark ? const Color(0xFF0E0E12) : const Color(0xFFFFFFFF);
          final a = await render(
            (c) => paintRingPaths(c, const Size.square(_size), pathF, dark: dark, dpr: _dpr, fullCore: idle),
          );
          final b = await render(
            (c) => paintRingShader(
              c,
              const Size.square(_size),
              shadeF,
              sh,
              dark: dark,
              dpr: _dpr,
              fullCore: idle,
              haloSigma: sigma,
            ),
          );
          final (mean, p99) = await diff(a, b, bg);
          worst = m.max(worst, p99);
          // measured: mean 0.6-1.9 and p99 at most 30 of 255 across these states
          expect(mean, lessThan(2.5), reason: name);
          expect(p99, lessThan(40), reason: name);
          // ignore: avoid_print
          print(
            'sigma ${sigma.toStringAsFixed(1)} $name: mean ${mean.toStringAsFixed(2)}, p99 ${p99.toStringAsFixed(1)}',
          );
          await savePair('${name}_s${sigma.round()}', a, b, bg);
        }
        // ignore: avoid_print
        print('sigma ${sigma.toStringAsFixed(1)} worst p99 ${worst.toStringAsFixed(1)}');
      }
    });
  });
}
