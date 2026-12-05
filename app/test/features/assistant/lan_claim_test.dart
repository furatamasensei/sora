// The #[test]s of core/src/claim.rs, ported to the Dart claim arbitration.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/assistant/engine/lan_claim.dart';

const int _end = 1800000000000;

void main() {
  test('clearer rival wins same sentence only', () {
    final c = Claims();
    final t = DateTime.now();
    c.heard('sora-claim pc 5.000 ${_end + 200}', 'laptop', t);
    expect(c.beaten('laptop', 3.0, _end, t), isTrue);
    expect(c.beaten('laptop', 6.0, _end, t), isFalse);
    expect(c.beaten('laptop', 3.0, _end + 2000, t), isFalse, reason: 'a later sentence');
  });

  test('closer device wins even when less clear', () {
    // The phone in hand hears it quieter than the laptop's AGC'd desk mic, and still answers.
    final c = Claims();
    final t = DateTime.now();
    c.heard('sora-claim hp 1.000 $_end', 'laptop', t);
    expect(c.beaten('laptop', 9.0, _end, t), isTrue);
  });

  test('same kind still uses clarity', () {
    final t = DateTime.now();
    final c = Claims()..heard('sora-claim pc 9.000 $_end', 'laptop', t);
    expect(c.beaten('laptop', 3.0, _end, t), isTrue);
    final d = Claims()..heard('sora-claim pc 1.000 $_end', 'laptop', t);
    expect(d.beaten('laptop', 3.0, _end, t), isFalse);
  });

  test('equal rank and score goes by name once', () {
    // Two rank-1 devices at the same 3-decimal score: the name decides, so exactly one answers.
    final t = DateTime.now();
    final c = Claims()..heard('sora-claim pc 5.123 $_end', 'lp', t);
    expect(c.beaten('lp', 5.123, _end, t), isTrue);
    final d = Claims()..heard('sora-claim lp 5.123 $_end', 'pc', t);
    expect(d.beaten('pc', 5.123, _end, t), isFalse);
  });

  test('late claimant yields to whoever went ahead', () {
    // The laptop claimed 1.5 s before a slow phone: it already answered, even if less clearly.
    final t = DateTime.now();
    final c = Claims()..heard('sora-claim laptop 2.000 $_end', 'hp', t);
    expect(c.beaten('hp', 5.0, _end - 300, t.add(const Duration(milliseconds: 1500))), isTrue);
    expect(c.beaten('hp', 5.0, _end - 300, t.add(const Duration(milliseconds: 100))), isFalse);
  });

  test('tie goes by rank', () {
    final t = DateTime.now();
    final c = Claims()..heard('sora-claim hp 4.000 $_end', 'laptop', t);
    expect(c.beaten('laptop', 4.0, _end, t), isTrue);
    final g = Claims()..heard('sora-claim laptop 4.000 $_end', 'hp', t);
    expect(g.beaten('hp', 4.0, _end, t), isFalse);
  });

  test('own echo and junk ignored', () {
    final c = Claims();
    final t = DateTime.now();
    c.heard('sora-claim hp 9.000 $_end', 'hp', t);
    c.heard('hello world', 'hp', t);
    c.heard('sora-claim laptop notanumber 5', 'hp', t);
    expect(c.hasPeers(t), isFalse);
    expect(c.beaten('hp', 1.0, _end, t), isFalse);
  });

  test('hello makes a peer for a minute', () {
    final c = Claims();
    final t = DateTime.now();
    c.heard('sora-here hp', 'laptop', t);
    expect(c.devices(t), ['hp']);
    expect(c.hasPeers(t.add(const Duration(seconds: 59))), isTrue);
    expect(c.hasPeers(t.add(const Duration(seconds: 61))), isFalse);
  });

  test('clarity is loudness over floor', () {
    expect(clarity(Int16List.fromList([1000, -1000]), 500.0), closeTo(2.0, 1e-3));
  });
}