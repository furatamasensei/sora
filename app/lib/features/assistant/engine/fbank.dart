// The voiceprint features (Kaldi-style log mel filterbank, WeSpeaker's input), a port of the
// `fbank`/`features`/`mel_bank` in core/src/voice.rs. The math runs in double and the result is
// stored f32, where Rust keeps f32 throughout: the values differ below the model's tolerance.
import 'dart:math' as math;
import 'dart:typed_data';

/// Mel bands per frame, the model's input width.
const int mels = 80;
const int _win = 400; // 25 ms
const int _hop = 160; // 10 ms
const int _nfft = 512;

/// Longer clips add little to the voiceprint but cost CPU.
const int maxSamples = 16000 * 6;

/// Fewer frames than this (0.4 s) give no usable voiceprint.
const int minFrames = 40;

/// Window for checking who is speaking: long enough for a stable voiceprint, short enough that a
/// second voice in the same utterance gets its own window.
const int partSamples = 16000 * 3 ~/ 2;

/// Model input for a clip: mean-normalised log mel filterbank, row-major T x [mels]; T is
/// `length ~/ mels`.
Float32List features(Int16List pcm) {
  final f = fbank(Int16List.sublistView(pcm, 0, math.min(pcm.length, maxSamples)));
  final frames = f.length ~/ mels;
  if (frames == 0) return f;
  // Per-utterance mean removal per mel band (CMN), cancels the mic's and room's frequency colouring.
  for (var m = 0; m < mels; m++) {
    var avg = 0.0;
    for (var t = 0; t < frames; t++) {
      avg += f[t * mels + m];
    }
    avg /= frames;
    for (var t = 0; t < frames; t++) {
      f[t * mels + m] -= avg;
    }
  }
  return f;
}

/// Kaldi-style log mel filterbank (25/10 ms, Hamming, pre-emphasis 0.97, DC removed, int16 scale):
/// the features WeSpeaker was trained on (plus [features]' mean normalisation). Row-major T x [mels].
Float32List fbank(Int16List pcm) {
  if (pcm.length < _win) return Float32List(0);
  final frames = 1 + (pcm.length - _win) ~/ _hop;
  final window = Float64List(_win);
  for (var i = 0; i < _win; i++) {
    window[i] = 0.54 - 0.46 * math.cos(2 * math.pi * i / (_win - 1));
  }
  final cos = Float64List(_nfft);
  final sin = Float64List(_nfft);
  for (var k = 0; k < _nfft; k++) {
    final a = 2 * math.pi * k / _nfft;
    cos[k] = math.cos(a);
    sin[k] = math.sin(a);
  }
  final mel = melBank;
  final out = Float32List(frames * mels);
  final x = Float64List(_win);
  final power = Float64List(_nfft ~/ 2);
  for (var f = 0; f < frames; f++) {
    final s = f * _hop;
    var mean = 0.0;
    for (var i = 0; i < _win; i++) {
      mean += pcm[s + i];
    }
    mean /= _win;
    for (var i = 0; i < _win; i++) {
      x[i] = pcm[s + i] - mean;
    }
    for (var i = _win - 1; i > 0; i--) {
      x[i] -= 0.97 * x[i - 1];
    }
    x[0] -= 0.97 * x[0];
    for (var i = 0; i < _win; i++) {
      x[i] *= window[i];
    }
    // Direct DFT of the 400 non-zero samples (zero-padded to 512), as the Rust does.
    for (var k = 0; k < power.length; k++) {
      var re = 0.0;
      var im = 0.0;
      for (var n = 0; n < _win; n++) {
        final idx = (k * n) % _nfft;
        re += x[n] * cos[idx];
        im -= x[n] * sin[idx];
      }
      power[k] = re * re + im * im;
    }
    for (var m = 0; m < mels; m++) {
      var v = 0.0;
      for (final (k, g) in mel[m]) {
        v += power[k] * g;
      }
      out[f * mels + m] = math.log(math.max(v, 1.1920929e-7)); // f32::EPSILON, as the Rust
    }
  }
  return out;
}

/// Triangular mel filters on Kaldi's mel scale, 20 Hz .. Nyquist, as sparse (fft bin, weight) lists.
final List<List<(int, double)>> _melBank = _melBankOf();

/// The triangular filters [fbank] uses, as (fft bin, weight) lists.
List<List<(int, double)>> get melBank => _melBank;

List<List<(int, double)>> _melBankOf() {
  double mel(double f) => 1127.0 * math.log(1.0 + f / 700.0);
  final lo = mel(20.0);
  final hi = mel(16000.0 / 2);
  final step = (hi - lo) / (mels + 1);
  final bank = <List<(int, double)>>[];
  for (var m = 0; m < mels; m++) {
    final l = lo + m * step;
    final c = lo + (m + 1) * step;
    final r = lo + (m + 2) * step;
    final filters = <(int, double)>[];
    for (var k = 0; k < _nfft ~/ 2; k++) {
      final f = mel(k * 16000.0 / _nfft);
      final w = f > l && f <= c
          ? (f - l) / (c - l)
          : (f > c && f < r ? (r - f) / (r - c) : 0.0);
      if (w > 0.0) filters.add((k, w));
    }
    bank.add(filters);
  }
  return bank;
}
