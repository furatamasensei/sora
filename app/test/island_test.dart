import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:yui_companion/ui/voice/island.dart';

void main() {
  const wa = Rect.fromLTWH(0, 32, 1920, 1048); // the work area measured on this machine

  test('pill is centred at the bottom, its window leaves room for the shadow', () {
    final pill = islandPillRect(wa);
    expect(pill, Rect.fromLTWH(960 - islandLong / 2, wa.bottom - islandGap - islandThick, islandLong, islandThick));
    expect(islandWindowRect(pill).size, Size(islandLong + 2 * islandMargin, islandThick + 2 * islandMargin));
  });

  test('shrinks in place before moving, moves before growing', () {
    const full = Rect.fromLTWH(188, 64, 1544, 984);
    final island = islandWindowRect(islandPillRect(wa));
    expect(islandSizeFirst(full, island), isTrue);
    expect(islandSizeFirst(island, full), isFalse);
  });
}
