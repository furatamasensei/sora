// The #[test]s of core/src/voice.rs, ported to the Dart fbank and voiceprint.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/assistant/engine/fbank.dart';
import 'package:sora/features/assistant/engine/voiceprint.dart';

void main() {
  test('fbank puts a tone in the right mel band', () {
    final pcm = Int16List.fromList([
      for (var i = 0; i < 16000; i++) (math.sin(2 * math.pi * 1000.0 * i / 16000.0) * 8000.0).toInt(),
    ]);
    final f = fbank(pcm);
    expect(f.length, 98 * mels);
    var loudest = 0;
    var max = double.negativeInfinity;
    for (var m = 0; m < mels; m++) {
      final v = f[50 * mels + m];
      if (v > max) {
        max = v;
        loudest = m;
      }
    }
    // 1 kHz = FFT bin 32: the loudest band must be the filter that weights bin 32 most.
    double weight(int m) {
      for (final (k, g) in melBank[m]) {
        if (k == 32) return g;
      }
      return 0.0;
    }

    var expected = 0;
    for (var m = 1; m < mels; m++) {
      if (weight(m) > weight(expected)) expected = m;
    }
    expect(loudest, expected);
  });

  test('quantized features round trip within a step', () {
    final f = Float32List.fromList([-9.87, 0.0, 0.04, 3.21, 12.6]);
    final back = dequantize(quantize(f));
    for (var i = 0; i < f.length; i++) {
      expect((f[i] - back[i]).abs(), lessThanOrEqualTo(0.05 + 1e-6), reason: '$back');
    }
  });

  test('json round trip', () {
    final v = Voiceprint(Float32List.fromList(List.filled(256, 0.0625)), 0.42);
    final back = Voiceprint.fromJson(v.toJson())!;
    expect(back.emb.toList(), v.emb.toList());
    expect(back.threshold, v.threshold);
    final wide = Voiceprint(Float32List.fromList(List.filled(256, -0.123456)), 0.4);
    expect(wide.toJson().length, lessThan(3000), reason: '${wide.toJson().length}');
  });

  test('enroll threshold sits below own samples', () {
    Float32List e(List<double> v) {
      final raw = Float32List(256);
      for (var i = 0; i < v.length; i++) {
        raw[i] = v[i];
      }
      return normalize(raw);
    }

    final embs = [e([1.0, 0.1, 0.0]), e([1.0, 0.0, 0.1]), e([0.9, 0.1, 0.1])];
    final vp = Voiceprint.enroll(embs);
    for (final x in embs) {
      expect(cosine(x, vp.emb), greaterThan(vp.threshold));
    }
    expect(cosine(e([0.0, 1.0, 0.0]), vp.emb), lessThan(vp.threshold));
  });
}