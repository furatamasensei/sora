// Geometry of the island: Sora's pill when her window is out of focus, a chip (like Gemini's overlay)
// locked to the bottom centre of the screen.
import 'dart:ui';

/// Room around the pill inside its window, so its shadow isn't cut off by the window's edge.
const islandMargin = 24.0;

/// Pill thickness, its length, and its distance from the screen edge (more than the shadow
/// margin: at 16 the window ran 8 px past the screen and the window manager pushed it back, measured).
const islandThick = 64.0, islandLong = 420.0, islandGap = 28.0;

/// Where the pill sits on screen: centred at the bottom of the work area `wa`.
Rect islandPillRect(Rect wa) =>
    Rect.fromLTWH(wa.center.dx - islandLong / 2, wa.bottom - islandGap - islandThick, islandLong, islandThick);

/// The island's window: the pill plus its shadow margin.
Rect islandWindowRect(Rect pill) => pill.inflate(islandMargin);

/// Whether a window going from `from` to `to` must be resized before it's moved. The window manager pushes
/// a window that is partly off screen back on (measured: the full window moved first to the island's spot
/// landed at 376,96), so the in-between rect must fit: shrink in place first, or move first and then grow.
bool islandSizeFirst(Rect from, Rect to) => to.width <= from.width && to.height <= from.height;
