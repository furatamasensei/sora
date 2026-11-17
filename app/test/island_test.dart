import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:yui_companion/island.dart';

void main() {
  const wa = Rect.fromLTWH(0, 32, 1920, 1048); // the work area measured on this machine

  test('nearest edge', () {
    expect(islandNearestEdge(wa, const Offset(960, 1000)), IslandEdge.bottom);
    expect(islandNearestEdge(wa, const Offset(960, 60)), IslandEdge.top);
    expect(islandNearestEdge(wa, const Offset(30, 500)), IslandEdge.left);
    expect(islandNearestEdge(wa, const Offset(1900, 500)), IslandEdge.right);
  });

  test('pill hugs its edge, oriented by it, kept on screen', () {
    final bottom = islandPillRect(wa, IslandEdge.bottom, const Offset(960, 900), islandPillSize(IslandEdge.bottom));
    expect(bottom, Rect.fromLTWH(960 - islandLong / 2, wa.bottom - islandGap - islandThick, islandLong, islandThick));
    // a side: vertical, and dragged off the top it's clamped back inside
    final left = islandPillRect(wa, IslandEdge.left, const Offset(10, 0), islandPillSize(IslandEdge.left));
    expect(left.size, const Size(islandThick, islandLong));
    expect(left.left, wa.left + islandGap);
    expect(left.top, wa.top + islandGap);
    // the window leaves room for the shadow
    expect(islandWindowRect(left).size, Size(islandThick + 2 * islandMargin, islandLong + 2 * islandMargin));
  });
}
