// The phone's mic and speaker without Rust: 16 kHz mono PCM16 in through `record` with Android's
// own echo canceller / noise suppressor, PCM16 out through flutter_soloud's buffer stream
// (port of app/native/hub/src/actors/phone/audio.rs; `level` is that file's log scale).
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:record/record.dart';

/// Sample rate of the mic stream and every voice model's input.
const int micRate = 16000;

/// One frame the voice loop reads: 100 ms, the phone's `CHUNK` (hub/actors/phone/mod.rs).
const int micFrame = micRate ~/ 10;

/// The reply stream's rate: replies, the chime and onboarding clips are 24 kHz in audio.rs.
const int speakerRate = 24000;

/// Loudness on the orb's log scale (0..1), as audio.rs `level`.
double levelOf(Int16List pcm) {
  if (pcm.isEmpty) return 0;
  var sum = 0.0;
  for (final v in pcm) {
    sum += v * v;
  }
  final rms = math.sqrt(sum / pcm.length);
  return ((math.log(math.max(rms, 1.0)) / math.ln10 - 1.5) / 3.0).clamp(0.0, 1.0);
}

/// The mic: 16 kHz mono PCM16 frames of [micFrame] samples, echo-cancelled and auto-gained by Android
/// without hardware noise suppression (which noise-gates distant voices to zeros on MediaTek/MIUI).
class Mic {
  AudioRecorder? _rec;
  StreamController<Int16List>? _frames;
  StreamSubscription<Uint8List>? _sub;

  /// Level of the last frame handed out (0 while closed).
  double level = 0.0;

  bool get isOpen => _frames != null;

  /// Opens the mic and starts [frames]; throws a `PlatformException` when the OS refuses it.
  Future<Stream<Int16List>> open() async {
    await close();
    final rec = AudioRecorder();
    final source = await rec.startStream(
      const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: micRate,
        numChannels: 1,
        echoCancel: true,
        noiseSuppress: false,
        autoGain: true,
        androidConfig: AndroidRecordConfig(
          useLegacy: false,
          // no in-communication mode: it turns playback into call audio (earpiece, narrow band); replies play as
          // media on the loudspeaker, and the echo guard in the voice loop drops Sora's own voice
          audioSource: AndroidAudioSource.voiceRecognition,
        ),
      ),
    );
    final ctrl = StreamController<Int16List>();
    final pending = <int>[];
    _rec = rec;
    _frames = ctrl;
    _sub = source.listen(
      (bytes) {
        pending.addAll(bytes);
        while (pending.length >= micFrame * 2) {
          final frame = Int16List(micFrame);
          for (var i = 0; i < micFrame; i++) {
            final j = i * 2;
            frame[i] = (pending[j] | (pending[j + 1] << 8)).toSigned(16);
          }
          pending.removeRange(0, micFrame * 2);
          level = levelOf(frame);
          ctrl.add(frame);
        }
      },
      onError: ctrl.addError,
      onDone: () {
        level = 0;
        ctrl.close();
      },
    );
    return ctrl.stream;
  }

  /// Closes the stream (the OS mic is released; another app's hotword can hear again).
  Future<void> close() async {
    await _sub?.cancel();
    _sub = null;
    final ctrl = _frames;
    _frames = null;
    if (ctrl != null && !ctrl.isClosed) await ctrl.close();
    final rec = _rec;
    _rec = null;
    if (rec != null) {
      try {
        await rec.stop();
      } catch (_) {}
      try {
        await rec.dispose();
      } catch (_) {}
    }
    level = 0;
  }
}

/// The phone's speaker: one PCM16 buffer stream at a time (a reply, the chime, a clip) at any
/// sample rate, with the level of what is audible right now.
class Speaker {
  final _soloud = SoLoud.instance;
  AudioSource? _source;
  SoundHandle? _handle;
  StreamSubscription<AudioVisualizationData>? _wave;
  double _level = 0.0;
  DateTime _levelAt = DateTime.fromMillisecondsSinceEpoch(0);

  bool get isPlaying => _handle != null && _soloud.getIsValidVoiceHandle(_handle!);

  /// How loud the reply is right now (0..1), 0 when nothing has played for 250 ms.
  double get level => DateTime.now().difference(_levelAt) < const Duration(milliseconds: 250) ? _level : 0.0;

  /// Starts the engine on the phone's loudspeaker: 24 kHz, played as media (call attributes put it on the
  /// earpiece in narrow band).
  Future<void> start() async {
    if (_soloud.isInitialized) return;
    await _soloud.init(
      sampleRate: speakerRate,
      channels: Channels.mono,
      lowLatency: false,
      androidAAudioAttributes: AndroidAAudioAttributes.mediaMusic,
    );
    _soloud.setVisualizationEnabled(true, windowSize: 256, kind: VisualizationKind.wave);
    _wave = _soloud.audioVisualizationEvents.listen((d) {
      if (d.wave.isEmpty || d.wave.first.isEmpty) {
        _level = 0;
      } else {
        final w = d.wave.first;
        var sum = 0.0;
        for (final v in w) {
          sum += v * v;
        }
        final rms = math.sqrt(sum / w.length) * 32768.0;
        _level = ((math.log(math.max(rms, 1.0)) / math.ln10 - 1.5) / 3.0).clamp(0.0, 1.0);
      }
      _levelAt = DateTime.now();
    });
  }

  /// Plays [pcm] (mono PCM16 at [rate]); a sound already playing is cut first.
  Future<void> play(Int16List pcm, int rate) async {
    await start();
    await stop();
    if (pcm.isEmpty) return;
    final source = _soloud.setBufferStream(
      maxBufferSizeBytes: pcm.lengthInBytes * 2 + 4096,
      sampleRate: rate,
      channels: Channels.mono,
      format: BufferType.s16le,
      bufferingTimeNeeds: 0,
    );
    _source = source;
    _soloud.addAudioDataStream(source, Uint8List.view(pcm.buffer, pcm.offsetInBytes, pcm.lengthInBytes));
    _soloud.setDataIsEnded(source);
    _handle = _soloud.play(source);
  }

  /// Cuts the sound and frees its buffer.
  Future<void> stop() async {
    final handle = _handle;
    _handle = null;
    if (handle != null && _soloud.isInitialized && _soloud.getIsValidVoiceHandle(handle)) {
      await _soloud.stop(handle);
    }
    final source = _source;
    _source = null;
    if (source != null && _soloud.isInitialized) await _soloud.disposeSource(source);
    _level = 0;
  }

  /// One open buffer stream to append to as audio arrives (a spoken reply, a live session);
  /// a sound already playing is cut first.
  Future<SpeakerStream> openStream({int rate = speakerRate}) async {
    await start();
    await stop();
    final source = _soloud.setBufferStream(
      // SoLoud keeps float32 (4 bytes a sample) and ends the stream once full: the old 4 MiB held ~44 s, so a
      // longer reply stopped mid-sentence. A cap only (nothing is reserved), sized for a 10-minute reply.
      maxBufferSizeBytes: rate * 4 * 600,
      sampleRate: rate,
      channels: Channels.mono,
      format: BufferType.s16le,
      bufferingTimeNeeds: 0,
      // released: what has played is dropped, and the engine counts it (getStreamTimeConsumed)
      bufferingType: BufferingType.released,
    );
    _source = source;
    _handle = _soloud.play(source);
    return SpeakerStream._(this, _soloud, source, _handle!, rate);
  }

  Future<void> close() async {
    await stop();
    await _wave?.cancel();
    _wave = null;
    if (_soloud.isInitialized) _soloud.deinit();
  }
}

/// A sound still being written: [write] appends PCM16 at the stream's rate, [end] marks the last
/// chunk, [close] cuts it now. Its level is the speaker's own (the orb reads the same meter).
class SpeakerStream {
  SpeakerStream._(this._speaker, this._soloud, this._source, this._handle, this._rate);
  final Speaker _speaker;
  final SoLoud _soloud;
  final AudioSource _source;
  final SoundHandle _handle;
  final int _rate;
  bool _closed = false;

  /// The bytes the speaker has actually played (what the bubble's text follows).
  int get playedBytes {
    if (_closed) return 0;
    try {
      return _soloud.getStreamTimeConsumed(_source).inMicroseconds * _rate * 2 ~/ 1000000;
    } catch (_) {
      return 0;
    }
  }

  bool get isPlaying => !_closed && _soloud.getIsValidVoiceHandle(_handle);

  void write(Uint8List pcm) {
    if (_closed || pcm.isEmpty) return;
    _soloud.addAudioDataStream(_source, pcm);
  }

  /// No more audio is coming: what is buffered still plays.
  void end() {
    if (_closed) return;
    _soloud.setDataIsEnded(_source);
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _speaker.stop();
  }
}