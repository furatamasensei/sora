// Voice activity detection on the mic stream: cuts it into utterances that end after a pause, a port of
// core/src/vad.rs. The speech detector's probability (Silero, set per frame) decides what is a voice; without it
// the loudness floor alone does.
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'audio_io.dart';

const int _frame = micRate ~/ 50; // 20 ms
const int _startFrames = 4; // 80 ms of voice opens an utterance
// 1.5 s of silence closes it (submit): at 800 ms the owner felt rushed, a breath mid-thought sent the sentence
const int _endFrames = 75;
const int _heldEndFrames = 100; // 2 s for a held turn (`hold`)
const int _keepTailFrames = 10; // keep 200 ms of the trailing silence so the last word isn't clipped
const int _preRoll = micRate * 3 ~/ 10; // 300 ms before the trigger, catches the first syllable
// DO NOT CHANGE (owner's order, 2026-12-06): no fixed length cap and no fixed time window. Voice
// mode kept dropping or cutting the owner mid-sentence (fixed 15 s cap, fixed 8 s window); every "simpler" cap
// brought it back. A turn lasts exactly as long as the owner speaks.
// No length limit on a turn (an owner may talk for half an hour): past a minute the speech so far goes out as a
// part at the next breath (0.3 s pause), past two minutes at once, and the turn goes on; memory stays bounded.
const int _segment = micRate * 60;
const int _hardSegment = micRate * 120;
const int _breathFrames = 15;
const int _recentFrames = 150; // 3 s
const int _minVoicedFrames = 15; // < 300 ms of voice = click/cough, dropped

class Utterance {
  Utterance(this.pcm, this.tailSecs, {this.partial = false});

  final Int16List pcm;

  /// A part of a turn still going on (cut at a breath): transcribed now, the turn's words joined at its end.
  final bool partial;

  /// Seconds between the end of speech and now (the silence that closed the utterance).
  final double tailSecs;
}

class Vad {
  double _noise = 0.0;
  final _frameBuf = <int>[];
  final _pre = ListQueue<int>();
  final _speech = <int>[];
  bool _inSpeech = false;
  int _voicedRun = 0;
  int _silentRun = 0;
  int _voicedTotal = 0;
  bool _held = false;

  /// A speech detector's probability for the frames being pushed, when there is one.
  double? _voice;

  /// The last 3 s of frame levels, always kept: their quiet end is the background (music) right now.
  final _recent = ListQueue<double>();

  /// Adapted background level (frame RMS).
  double get noiseFloor => _noise;

  /// How likely the samples pushed next are a human voice (0..1); kept until changed.
  void setVoice(double p) => _voice = p;

  bool get speaking => _inSpeech;

  /// The turn in progress waits for a longer pause before it ends (the owner cut Sora off and keeps talking).
  void hold() => _held = _inSpeech;

  /// Samples of actual voice in the utterance in progress (no pre-roll or pauses; 0 when silent).
  int get voiced => _inSpeech ? _voicedTotal * _frame : 0;

  /// Speech so far of the utterance in progress (empty when silent).
  Int16List get current => _inSpeech ? Int16List.fromList(_speech) : Int16List(0);

  /// The 20th percentile of the recent frame levels: the background (music, a fan) right now.
  double get background {
    final v = _recent.toList()..sort();
    return v.isEmpty ? 0.0 : v[v.length ~/ 5];
  }

  List<Utterance> push(Int16List samples) {
    final out = <Utterance>[];
    for (final s in samples) {
      _frameBuf.add(s);
      if (_frameBuf.length == _frame) {
        final f = Int16List.fromList(_frameBuf);
        _frameBuf.clear();
        final u = _onFrame(f);
        if (u != null) out.add(u);
      }
    }
    return out;
  }

  Utterance? _onFrame(Int16List f) {
    var sum = 0.0;
    for (final v in f) {
      sum += v * v;
    }
    final rms = math.sqrt(sum / f.length);
    if (_noise == 0.0) _noise = rms;
    _recent.addLast(rms);
    if (_recent.length > _recentFrames) _recent.removeFirst();
    // 3x the floor and at least 1200; with a speech detector the loudness bar drops to the background
    // (music lifts the floor, and the owner talking over it is ~2x, not 3x).
    final p = _voice;
    // DO NOT CHANGE (owner's order, 2026-12-06): with the speech detector, Silero decides what is a voice
    // (it tells a voice from a fan, AC or white noise); loudness only has to clear the background. Never put a fixed
    // loudness bar back (it was 1200): an owner 60 cm from the phone, not facing it, was taken for silence and voice
    // mode closed while they talked. Do not lock speech on volume.
    final voiced = p == null ? rms > math.max(_noise * 3.0, 1200.0) : p > 0.5 && rms > math.max(background * 1.5, 150.0);
    if (voiced) {
      _voicedRun += 1;
      _silentRun = 0;
    } else {
      _silentRun += 1;
      _voicedRun = 0;
    }
    if (!_inSpeech) {
      // Falls fast, rises slowly: a sudden voice can't lift the floor, a steady new hum can.
      final k = rms < _noise ? 0.1 : 0.005;
      _noise += (rms - _noise) * k;
      _pre.addAll(f);
      while (_pre.length > _preRoll) {
        _pre.removeFirst();
      }
      if (_voicedRun >= _startFrames) {
        _inSpeech = true;
        _speech
          ..clear()
          ..addAll(_pre);
        _pre.clear();
        _voicedTotal = _voicedRun;
      }
      return null;
    }
    _speech.addAll(f);
    _voicedTotal += voiced ? 1 : 0;
    final end = _held ? _heldEndFrames : _endFrames;
    if (_silentRun < end) {
      final breath = _speech.length >= _segment && _silentRun >= _breathFrames;
      if (!breath && _speech.length < _hardSegment) return null;
      final part = Int16List.fromList(_speech);
      _speech.clear();
      return Utterance(part, 0, partial: true);
    }
    final tail = _silentRun;
    _inSpeech = false;
    _held = false;
    _silentRun = 0;
    _voicedRun = 0;
    // the silence past the kept tail is cut (Int16List is fixed-length: cut before copying)
    final keep = math.max(0, _speech.length - math.max(0, tail - _keepTailFrames) * _frame);
    final pcm = Int16List.fromList(_speech.sublist(0, keep));
    _speech.clear();
    return _voicedTotal >= _minVoicedFrames ? Utterance(pcm, tail * 0.02) : null;
  }
}