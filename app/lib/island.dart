// Geometry of the island: Sora's pill when her window is out of focus. It hugs the screen edge nearest to
// where the user leaves it: a chip (like Gemini's overlay) along the top or bottom, upright (orb on top)
// along the sides.
import 'dart:ui';

enum IslandEdge { top, bottom, left, right }

/// Room around the pill inside its window, so its shadow isn't cut off by the window's edge.
const islandMargin = 24.0;

/// Pill thickness, its length, and its distance from the screen edge (more than the shadow
/// margin: at 16 the window ran 8 px past the screen and the window manager pushed it back, measured).
const islandThick = 64.0, islandLong = 420.0, islandGap = 28.0;

bool islandVertical(IslandEdge e) => e == IslandEdge.left || e == IslandEdge.right;

Size islandPillSize(IslandEdge e) =>
    islandVertical(e) ? const Size(islandThick, islandLong) : const Size(islandLong, islandThick);

/// The screen edge nearest to `c` (a point on screen) within the work area `wa`.
IslandEdge islandNearestEdge(Rect wa, Offset c) {
  final d = {
    IslandEdge.left: c.dx - wa.left,
    IslandEdge.right: wa.right - c.dx,
    IslandEdge.top: c.dy - wa.top,
    IslandEdge.bottom: wa.bottom - c.dy,
  };
  return d.entries.reduce((a, b) => b.value < a.value ? b : a).key;
}

/// Where the pill sits on screen: against `edge`, centred on `c` along it, kept inside the work area.
Rect islandPillRect(Rect wa, IslandEdge edge, Offset c, Size s) {
  double clampX(double x) => x.clamp(wa.left + islandGap, wa.right - islandGap - s.width);
  double clampY(double y) => y.clamp(wa.top + islandGap, wa.bottom - islandGap - s.height);
  return switch (edge) {
    IslandEdge.bottom => Rect.fromLTWH(clampX(c.dx - s.width / 2), wa.bottom - islandGap - s.height, s.width, s.height),
    IslandEdge.top => Rect.fromLTWH(clampX(c.dx - s.width / 2), wa.top + islandGap, s.width, s.height),
    IslandEdge.left => Rect.fromLTWH(wa.left + islandGap, clampY(c.dy - s.height / 2), s.width, s.height),
    IslandEdge.right => Rect.fromLTWH(wa.right - islandGap - s.width, clampY(c.dy - s.height / 2), s.width, s.height),
  };
}

/// The island's window: the pill plus its shadow margin.
Rect islandWindowRect(Rect pill) => pill.inflate(islandMargin);
