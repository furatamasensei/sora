// The openWakeWord chain (mel spectrogram → speech embedding → classifier) on flutter_onnxruntime,
// a port of host/src/wake.rs. The phone itself never had this on device: it wakes on its own
// transcription (core/src/agent.rs `hear_wake` + core/src/text.rs `wake_match`), so this stays the
// desktop's fast wake path and the phone uses it only once a classifier ships (`hai_sora.onnx`, not
// in app/assets/models today, exactly as on the desktop).
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';

const int wakeRate = 16000;

/// One push of the pipeline: 80 ms, which yields one embedding frame.
const int wakeFrame = 1280;

/// Mel frames in an embedding window (8 mel frames of hop = one 80 ms step).
const int _melWindow = 76;

/// Embedding frames in a classifier window (16 × 80 ms = 1.28 s).
const int _ctx = 16;
const int _embSize = 96;
const int _melBins = 32;

/// The mel model pads its input by 3 frames (480 samples) of context.
const int _melPad = 480;
const int _melHistory = 970; // 10 s, as openWakeWord keeps
const int _featHistory = 120;
const double wakeThreshold = 0.25;
const Duration wakeDebounce = Duration(milliseconds: 1500);

/// Soft far-field AGC gain for [samples] before feeding melspectrogram.onnx.
/// Leaves pure silence/room hiss (rms < 40) and close-mic speech (rms >= 2800) untouched.
double wakeAgcGain(Iterable<int> samples) {
  var count = 0;
  var sumSq = 0.0;
  var peak = 0.0;
  for (final s in samples) {
    final v = s.toDouble();
    final abs = v.abs();
    if (abs > peak) peak = abs;
    sumSq += v * v;
    count++;
  }
  if (count == 0) return 1.0;
  final rms = math.sqrt(sumSq / count);
  const minRms = 40.0;
  const targetRms = 2800.0;
  const maxGain = 12.0;
  const peakCap = 28000.0;
  if (rms < minRms || rms >= targetRms) return 1.0;
  final desired = math.min(maxGain, targetRms / rms);
  final limited = peak > 0 ? math.min(desired, peakCap / peak) : desired;
  return math.max(1.0, limited);
}

class WakeDetector {
  WakeDetector._(this._mel, this._melIn, this._emb, this._embIn, this._clf, this._clfIn)
      : _mels = ListQueue<Float32List>.from(List.generate(_melWindow, (_) => Float32List(_melBins)..fillRange(0, _melBins, 1.0)));

  static const dir = 'assets/models';

  final OrtSession _mel;
  final String _melIn;
  final OrtSession _emb;
  final String _embIn;
  final OrtSession _clf;
  final String _clfIn;

  /// The last second of raw audio (the mel model reads only its tail, with padding).
  final _raw = ListQueue<int>();

  /// Samples that do not complete an 80 ms frame yet.
  final _pending = <int>[];

  /// Mel frames, initialised to ones exactly like `AudioFeatures` in openWakeWord.
  final ListQueue<Float32List> _mels;
  final _feats = ListQueue<Float32List>();
  DateTime? _lastHit;
  double _score = 0.0;
  double _maxScore = 0.0;

  /// Loads the three models from [dir]; throws when one is missing or unreadable.
  static Future<WakeDetector> load() async {
    final rt = OnnxRuntime();
    final opts = OrtSessionOptions(intraOpNumThreads: 1, interOpNumThreads: 1, useArena: false);
    final opened = <OrtSession>[];
    Future<(OrtSession, String)> open(String name) async {
      final path = '$dir/$name';
      try {
        final session = await rt.createSessionFromAsset(path, options: opts);
        opened.add(session);
        return (session, session.inputNames.first);
      } catch (e) {
        for (final s in opened) {
          await s.close();
        }
        throw StateError('$path tidak ada: $e');
      }
    }

    try {
      final (mel, melIn) = await open('melspectrogram.onnx');
      final (emb, embIn) = await open('embedding_model.onnx');
      final (clf, clfIn) = await open('hai_sora.onnx');
      return WakeDetector._(mel, melIn, emb, embIn, clf, clfIn);
    } catch (_) {
      for (final s in opened) {
        await s.close();
      }
      rethrow;
    }
  }

  /// Clears buffered audio and rolling features (e.g. when reopening the mic).
  void reset() {
    _raw.clear();
    _pending.clear();
    _feats.clear();
    _mels
      ..clear()
      ..addAll(List.generate(_melWindow, (_) => Float32List(_melBins)..fillRange(0, _melBins, 1.0)));
    _score = 0.0;
    _maxScore = 0.0;
  }

  /// The last classifier score (0..1), for logging and scoring clips.
  double get score => _score;

  /// The highest score since the last call, then resets it (per-utterance diagnostics).
  double takeMax() {
    final m = _maxScore;
    _maxScore = 0.0;
    return m;
  }

  /// Feeds mic audio at any chunk size. True when the classifier crosses [wakeThreshold] and nothing
  /// fired in the last [wakeDebounce].
  Future<bool> push(Int16List pcm) async {
    _pending.addAll(pcm);
    var hit = false;
    while (_pending.length >= wakeFrame) {
      final frame = Int16List.fromList(_pending.sublist(0, wakeFrame));
      _pending.removeRange(0, wakeFrame);
      _raw.addAll(frame);
      while (_raw.length > wakeRate) {
        _raw.removeFirst();
      }
      hit = await _frame() || hit;
    }
    return hit;
  }

  /// One 80 ms step of openWakeWord's streaming pipeline.
  Future<bool> _frame() async {
    final n = math.min(_raw.length, wakeFrame + _melPad);
    final gain = wakeAgcGain(_raw);
    final audio = Float32List(n);
    var i = 0;
    for (final s in _raw.skip(_raw.length - n)) {
      audio[i++] = (s * gain).clamp(-32768.0, 32767.0);
    }
    final spec = await _run(_mel, _melIn, audio, [1, n]);
    if (spec == null) return false;
    final frames = spec.length ~/ _melBins;
    for (var f = 0; f < frames; f++) {
      final mel = Float32List(_melBins);
      for (var m = 0; m < _melBins; m++) {
        mel[m] = spec[f * _melBins + m] / 10.0 + 2.0; // openWakeWord's transform to match TF
      }
      _mels.addLast(mel);
    }
    while (_mels.length > _melHistory) {
      _mels.removeFirst();
    }
    // One new embedding per 80 ms chunk, on the window ending at the newest mel frame.
    if (_mels.length >= _melWindow) {
      final win = Float32List(_melWindow * _melBins);
      var j = 0;
      for (final m in _mels.skip(_mels.length - _melWindow)) {
        win.setRange(j, j + _melBins, m);
        j += _melBins;
      }
      final v = await _run(_emb, _embIn, win, [1, _melWindow, _melBins, 1]);
      if (v != null && v.length >= _embSize) {
        _feats.addLast(Float32List.sublistView(v, v.length - _embSize));
        while (_feats.length > _featHistory) {
          _feats.removeFirst();
        }
      }
    }
    if (_feats.length < _ctx) return false;
    final win = Float32List(_ctx * _embSize);
    var j = 0;
    for (final f in _feats.skip(_feats.length - _ctx)) {
      win.setRange(j, j + _embSize, f);
      j += _embSize;
    }
    final v = await _run(_clf, _clfIn, win, [1, _ctx, _embSize]);
    if (v == null) return false;
    _score = v.isEmpty ? 0.0 : v.first;
    _maxScore = math.max(_maxScore, _score);
    final last = _lastHit;
    if (_score < wakeThreshold || (last != null && DateTime.now().difference(last) < wakeDebounce)) return false;
    _lastHit = DateTime.now();
    return true;
  }

  /// A failed run is not an error here (a dropped 80 ms step costs nothing), as in the Rust.
  Future<Float32List?> _run(OrtSession session, String input, Float32List data, List<int> shape) async {
    final x = await OrtValue.fromList(data, shape);
    try {
      final out = await session.run({input: x});
      try {
        if (out.isEmpty) return null;
        final flat = await out.values.first.asFlattenedList();
        return Float32List.fromList([for (final v in flat) (v as num).toDouble()]);
      } finally {
        for (final v in out.values) {
          await v.dispose();
        }
      }
    } catch (_) {
      return null;
    } finally {
      await x.dispose();
    }
  }

  Future<void> close() async {
    await _mel.close();
    await _emb.close();
    await _clf.close();
  }
}