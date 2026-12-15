// Silero VAD (MIT, snakers4/silero-vad, 16 kHz op15) on flutter_onnxruntime: the chance that the last 32 ms are
// speech. It stands in for the hub's RNNoise voice probability, so a soft syllable or a short pause mid-sentence is
// still "talking" and the VAD does not end the turn on loudness alone.
import 'dart:typed_data';

import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
// ignore: implementation_imports, the only way to make an int64 tensor in a browser (see [SpeechProb._rate])
import 'package:flutter_onnxruntime/src/flutter_onnxruntime_platform_interface.dart';
import 'package:sora/core/platform.dart';

/// Keeps Silero VAD locked to live audio: when inference falls behind, drops stale samples
/// while preserving the 64-sample continuity context immediately preceding the newest window.
void trimSpeechPending(
  List<double> pending,
  Float32List ctx, {
  int window = SpeechProb.window,
  int maxPending = SpeechProb.maxPending,
}) {
  if (pending.length <= maxPending) return;
  final keepStart = pending.length - window;
  final ctxStart = keepStart - ctx.length;
  if (ctxStart >= 0) {
    for (var i = 0; i < ctx.length; i++) {
      ctx[i] = pending[ctxStart + i];
    }
  }
  pending.removeRange(0, keepStart);
}

class SpeechProb {
  SpeechProb._(this._session, this._sr);

  static const modelAsset = 'assets/models/silero_vad.onnx';
  static const window = 512; // 32 ms at 16 kHz
  static const maxPending = window * 4; // 128 ms max backlog
  static const _context = 64; // v5 reads the 64 samples before each window too

  final OrtSession _session;
  final OrtValue _sr;
  var _state = Float32List(2 * 128);
  final _ctx = Float32List(_context);
  final _pending = <double>[];
  bool _busy = false;

  static Future<SpeechProb> load() async {
    final opts = OrtSessionOptions(intraOpNumThreads: 1, interOpNumThreads: 1, useArena: false);
    final session = await OnnxRuntime().createSessionFromAsset(assetPath(modelAsset), options: opts);
    return SpeechProb._(session, await _rate());
  }

  /// The model's int64 sample rate. JavaScript has no Int64List, and its BigInt64Array takes text, not numbers.
  static Future<OrtValue> _rate() async => isWeb
      ? OrtValue.fromMap(await FlutterOnnxruntimePlatform.instance.createOrtValue('int64', ['16000'], []))
      : OrtValue.fromList(Int64List.fromList([16000]), []);

  /// Feeds mic samples; [onProb] gets each full window's speech probability (0..1). Windows queue while one runs.
  Future<void> push(Int16List pcm, void Function(double p) onProb) async {
    for (final s in pcm) {
      _pending.add(s / 32768.0);
    }
    trimSpeechPending(_pending, _ctx);
    if (_busy) return;
    _busy = true;
    try {
      while (_pending.length >= window) {
        trimSpeechPending(_pending, _ctx);
        final x = Float32List(_context + window)
          ..setAll(0, _ctx)
          ..setAll(_context, _pending.take(window));
        _pending.removeRange(0, window);
        _ctx.setAll(0, x.sublist(window));
        onProb(await _run(x));
      }
    } finally {
      _busy = false;
    }
  }

  Future<double> _run(Float32List x) async {
    final input = await OrtValue.fromList(x, [1, x.length]);
    final state = await OrtValue.fromList(_state, [2, 1, 128]);
    final out = await _session.run({'input': input, 'state': state, 'sr': _sr});
    try {
      final p = (await out['output']!.asFlattenedList()).first as num;
      _state = Float32List.fromList([for (final v in await out['stateN']!.asFlattenedList()) (v as num).toDouble()]);
      return p.toDouble();
    } finally {
      for (final v in [input, state, ...out.values]) {
        await v.dispose();
      }
    }
  }

  /// A new utterance stream (the mic reopened): the model forgets what it heard.
  void reset() {
    _state = Float32List(2 * 128);
    _ctx.fillRange(0, _context, 0);
    _pending.clear();
  }

  Future<void> close() async {
    await _sr.dispose();
    await _session.close();
  }
}
