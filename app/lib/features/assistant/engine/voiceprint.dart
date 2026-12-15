// The owner's voiceprint: WeSpeaker embeddings from fbank features and the owner match, a port of
// core/src/voice.rs (Voiceprint, cosine, quantize) and the phone's wrappers in
// app/native/hub/src/actors/phone/owner_voice.rs.
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:sora/core/platform.dart';

import 'fbank.dart';

/// Voice-setup takes the owner records.
const int enrollTakes = 5;

/// L2-normalised copy of [v].
Float32List normalize(Float32List v) {
  var n = 0.0;
  for (final x in v) {
    n += x * x;
  }
  n = math.sqrt(n);
  if (n < 1e-9) n = 1e-9;
  final out = Float32List(v.length);
  for (var i = 0; i < v.length; i++) {
    out[i] = v[i] / n;
  }
  return out;
}

/// Dot product of two L2-normalised vectors (the cosine they carry).
double cosine(Float32List a, Float32List b) {
  var s = 0.0;
  for (var i = 0; i < math.min(a.length, b.length); i++) {
    s += a[i] * b[i];
  }
  return s;
}

/// Features as bytes for the account (a compact voiceprint): 0.1 steps, ±12.7.
Uint8List quantize(Float32List f) => Uint8List.fromList([for (final v in f) (v * 10).round().clamp(-127, 127) & 0xff]);

Float32List dequantize(Uint8List b) =>
    Float32List.fromList([for (final v in b) (v >= 128 ? v - 256 : v) / 10.0]);

/// `pcm` cut into [partSamples]; a trailing scrap shorter than half a part joins the previous one.
List<Int16List> parts(Int16List pcm) {
  final out = <Int16List>[
    for (var i = 0; i < pcm.length; i += partSamples)
      Int16List.sublistView(pcm, i, math.min(i + partSamples, pcm.length)),
  ];
  if (out.length > 1 && out.last.length < partSamples ~/ 2) {
    final scrap = out.removeLast();
    final merged = Int16List(out.last.length + scrap.length);
    merged
      ..setRange(0, out.last.length, out.last)
      ..setRange(out.last.length, merged.length, scrap);
    out[out.length - 1] = merged;
  }
  return out;
}

/// The owner's enrolled voice.
class Voiceprint {
  const Voiceprint(this.emb, this.threshold);

  final Float32List emb;
  final double threshold;

  /// Mean of the enrollment voiceprints; threshold starts a margin below the least similar sample
  /// (leave-one-out), so the owner's own takes pass but other voices, which score far lower, don't.
  factory Voiceprint.enroll(List<Float32List> embs) {
    if (embs.isEmpty) throw ArgumentError('tidak ada rekaman suara');
    Float32List mean({int? skip}) {
      final m = Float32List(embs.first.length);
      for (var i = 0; i < embs.length; i++) {
        if (i == skip) continue;
        final e = embs[i];
        for (var j = 0; j < m.length; j++) {
          m[j] += e[j];
        }
      }
      return normalize(m);
    }

    var worst = 1.0;
    for (var i = 0; i < embs.length; i++) {
      worst = math.min(worst, cosine(embs[i], mean(skip: i)));
    }
    // Measured on this mic: owner 0.69-0.85, other people 0.05-0.21; short wake phrases score lower.
    return Voiceprint(mean(), (worst - 0.2).clamp(0.35, 0.6).toDouble());
  }

  /// 4 decimals (cosines don't move): ~2 KB, quick to send and store (f32 precision made 4.6 KB).
  String toJson() =>
      '{"emb":[${emb.map((x) => x.toStringAsFixed(4)).join(',')}],"threshold":${threshold.toStringAsFixed(4)}}';

  /// A stored or account voiceprint; null when unreadable or not 256 values.
  static Voiceprint? fromJson(String s) {
    final Object? v;
    try {
      v = jsonDecode(s);
    } catch (_) {
      return null;
    }
    if (v is! Map) return null;
    final raw = v['emb'];
    if (raw is! List) return null;
    final emb = Float32List.fromList([for (final x in raw) if (x is num) x.toDouble()]);
    if (emb.length != 256) return null;
    return Voiceprint(emb, (v['threshold'] as num?)?.toDouble() ?? 0.5);
  }
}

/// WeSpeaker ResNet34 (VoxCeleb) through ONNX Runtime: (frames x [mels]) features in, embedding out.
class VoiceEmbedder {
  VoiceEmbedder._(this._session, this._input);

  static const modelAsset = 'assets/models/wespeaker_en_voxceleb_resnet34.onnx';

  final OrtSession _session;
  final String _input;

  static Future<VoiceEmbedder> load() async {
    final session = await OnnxRuntime().createSessionFromAsset(
      assetPath(modelAsset),
      options: OrtSessionOptions(intraOpNumThreads: 2, interOpNumThreads: 1, useArena: false),
    );
    return VoiceEmbedder._(session, session.inputNames.first);
  }

  Future<void> close() => _session.close();

  Future<Float32List> embedFeatures(Float32List feats) async {
    final frames = feats.length ~/ mels;
    final x = await OrtValue.fromList(feats, [1, frames, mels]);
    final out = await _session.run({_input: x});
    try {
      final data = await out.values.first.asFlattenedList();
      return Float32List.fromList([for (final v in data) (v as num).toDouble()]);
    } finally {
      await x.dispose();
      for (final v in out.values) {
        await v.dispose();
      }
    }
  }

  /// L2-normalised voiceprint of a 16 kHz clip.
  Future<Float32List> embed(Int16List pcm) async {
    final f = features(pcm);
    if (f.length ~/ mels < minFrames) throw StateError('ucapan terlalu pendek untuk dikenali suaranya');
    return normalize(await embedFeatures(f));
  }

  /// Keeps only the parts of `pcm` spoken by the owner. Returns (owner audio, score per part).
  Future<({Int16List keep, List<double> scores})> ownerParts(Int16List pcm, Voiceprint vp) async {
    final keep = <int>[];
    final scores = <double>[];
    for (final p in parts(pcm)) {
      // Too short to embed (a lone syllable): can't tell, so not trusted.
      var s = 0.0;
      try {
        s = cosine(await embed(p), vp.emb);
      } catch (_) {
        s = 0.0;
      }
      scores.add(s);
      if (s >= vp.threshold) keep.addAll(p);
    }
    return (keep: Int16List.fromList(keep), scores: scores);
  }
}

/// A follow-up in the open conversation: all of `pcm` when its best part sounds like the owner.
Future<Int16List?> ownerFollowUp(VoiceEmbedder model, Int16List pcm, Voiceprint vp) async {
  final scores = (await model.ownerParts(pcm, vp)).scores;
  return scores.any((s) => s >= vp.threshold) ? pcm : null;
}

/// The owner's parts of `pcm`, or null when none sounds like them.
Future<Int16List?> ownerAudio(VoiceEmbedder model, Int16List pcm, Voiceprint vp) async {
  final keep = (await model.ownerParts(pcm, vp)).keep;
  return keep.isEmpty ? null : keep;
}