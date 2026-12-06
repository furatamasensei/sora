// The #[test]s of core/src/vad.rs, ported to the Dart VAD.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/assistant/engine/audio_io.dart';
import 'package:sora/features/assistant/engine/vad.dart';

const int _s = micRate;

Int16List _noise(int n) => Int16List.fromList([for (var i = 0; i < n; i++) ((i * 7919) % 400) - 200]);

Int16List _tone(int n) => _toneAt(n, 8000.0);

Int16List _toneAt(int n, double amp) =>
    Int16List.fromList([for (var i = 0; i < n; i++) (math.sin(i * 0.2) * amp).toInt()]);

extension on List<int> {
  Int16List toInt16() => Int16List.fromList(this);
}

void main() {
  test('voice gate ignores loud non-voice', () {
    final v = Vad();
    v.setVoice(0.1); // loud, but the speech detector hears no voice in it (music, white noise)
    expect(v.push(_noise(_s)), isEmpty);
    expect(v.push(_tone(_s * 3)), isEmpty);
    expect(v.speaking, isFalse);
  });

  test('voice gate hears speech over music and ends on its pause', () {
    final v = Vad();
    v.setVoice(0.9); // a song with vocals: RNNoise hears a voice in it all along
    // shortcut: the song's first ~0.6 s can open one short turn before the background catches up; the
    // voice-share check before STT is what drops that one
    v.push(_toneAt(_s * 4, 3000.0));
    expect(v.speaking, isFalse, reason: 'the song alone holds no turn open');
    var turns = v.push(_toneAt(_s, 9000.0)); // the owner talks over it
    expect(v.speaking, isTrue);
    turns = [...turns, ...v.push(_toneAt(_s * 2, 3000.0))]; // stops; the music goes on
    expect(v.speaking, isFalse, reason: 'their pause ends the turn though the music plays on');
    expect(turns, hasLength(1));
  });

  test('one utterance after pause', () {
    final v = Vad();
    expect(v.push(_noise(_s)), isEmpty);
    expect(v.push(_tone(_s)), isEmpty);
    expect(v.speaking, isTrue);
    expect(v.push(_noise(_s)), isEmpty, reason: 'a 1 s breath does not end the turn');
    final u = v.push(_noise(_s * 6 ~/ 10));
    expect(u, hasLength(1));
    final secs = u.single.pcm.length / _s;
    expect(secs, inInclusiveRange(1.3, 1.6), reason: '$secs'); // ~0.3 pre-roll + 1.0 voice + 0.2 tail
    expect(u.single.tailSecs, closeTo(1.5, 0.05));
    expect(v.speaking, isFalse);
  });

  test('short click is ignored', () {
    final v = Vad();
    v.push(_noise(_s));
    v.push(_tone(_s ~/ 10));
    expect(v.push(_noise(_s * 2)), isEmpty);
  });

  test('a long talk has no length limit: parts go out at breaths and the turn ends only on its pause', () {
    final v = Vad();
    v.push(_noise(_s));
    expect(v.push(_tone(_s * 59)), isEmpty, reason: 'under a minute nothing goes out');
    expect(v.speaking, isTrue);
    final part = v.push([..._tone(_s * 2), ..._noise(_s * 4 ~/ 10)].toInt16());
    expect(part, hasLength(1), reason: 'past a minute the next breath sends a part');
    expect(part.single.partial, isTrue);
    expect(v.speaking, isTrue, reason: 'and the turn goes on');
    // no breath at all for two minutes: a part goes out anyway, memory stays bounded
    final unbroken = v.push(_tone(_s * 121));
    expect(unbroken.where((u) => u.partial), hasLength(1));
    final end = v.push(_noise(_s * 2));
    expect(end, hasLength(1));
    expect(end.single.partial, isFalse);
    expect(v.speaking, isFalse);
  });

  test('with the speech detector a quiet voice far from the mic counts, white noise does not', () {
    final v = Vad();
    v.setVoice(0.02);
    expect(v.push(_noise(_s * 2)), isEmpty, reason: 'hiss: the detector hears no voice');
    v.setVoice(0.95);
    v.push(_toneAt(_s, 600.0)); // about a fifth of the old 1200 bar
    expect(v.speaking, isTrue);
  });

  /// After cutting Sora off the owner keeps talking: a 1.7 s pause must not end that turn (seen on the
  /// phone: "Ayo, sora" went out alone and the rest of the sentence came as a second command).
  test('held turn survives a pause', () {
    final v = Vad();
    v.push(_noise(_s));
    v.push(_tone(_s));
    v.hold();
    expect(v.push(_noise(_s * 17 ~/ 10)), isEmpty, reason: 'a 1.7 s pause ends a normal turn, not a held one');
    v.push(_tone(_s));
    final u = v.push(_noise(_s * 2));
    expect(u, hasLength(1), reason: 'one turn with both halves');
    expect(u.single.pcm.length, greaterThan(_s * 3), reason: '${u.single.pcm.length}');
    v.push(_tone(_s));
    expect(v.push(_noise(_s * 17 ~/ 10)), hasLength(1), reason: 'the next turn ends at the normal pause again');
  });
}