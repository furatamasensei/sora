import 'package:flutter_test/flutter_test.dart';
import 'package:sora/features/assistant/engine/phone_engine.dart' show ensureGate;

/// The gate's decisions on their own: the page only opens for what is missing, and never with the app off screen.
void main() {
  test('every key already granted: true, and no page', () async {
    var asked = 0;
    final ok = await ensureGate(
      keys: const ['Mikrofon'],
      granted: const {'Mikrofon': true},
      inFront: true,
      page: (_) async {
        asked++;
        return true;
      },
    );
    expect(ok, isTrue);
    expect(asked, 0);
  });

  test('the app is not in front (assistant card, scheduled action): false, no page', () async {
    var asked = 0;
    final ok = await ensureGate(
      keys: const ['Mikrofon'],
      granted: const {'Mikrofon': false},
      inFront: false,
      page: (_) async {
        asked++;
        return true;
      },
    );
    expect(ok, isFalse);
    expect(asked, 0);
  });

  test('only the missing keys are asked for, and the page\'s answer is the result', () async {
    List<String>? asked;
    final granted = await ensureGate(
      keys: const ['Telepon', 'Kontak'],
      granted: const {'Telepon': true, 'Kontak': false},
      inFront: true,
      page: (keys) async {
        asked = keys;
        return true;
      },
    );
    expect(asked, ['Kontak']);
    expect(granted, isTrue);

    final refused = await ensureGate(
      keys: const ['Kontak'],
      granted: const {'Kontak': false},
      inFront: true,
      page: (_) async => false,
    );
    expect(refused, isFalse);
  });

  test('no page hook at all: false, never granted silently', () async {
    final ok = await ensureGate(
      keys: const ['Mikrofon'],
      granted: const {'Mikrofon': false},
      inFront: true,
      page: null,
    );
    expect(ok, isFalse);
  });
}
