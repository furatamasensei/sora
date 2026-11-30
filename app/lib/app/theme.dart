import 'package:material_ui/material_ui.dart';

const _seed = Color(0xFF8E7CC3);

/// The brand purple at full depth: the dark scheme's primary is a pale lilac, too faint for the one main action.
final _deep = ColorScheme.fromSeed(seedColor: _seed).primary;

/// The screen's one main action as a round icon button (the chat's send): deep purple with white, in both themes.
final strongAction = IconButton.styleFrom(backgroundColor: _deep, foregroundColor: Colors.white);

final lightTheme = _lines(ThemeData(colorSchemeSeed: _seed, fontFamily: 'Inter'));

/// AMOLED black background; raised surfaces (drawer, cards) keep the scheme's dark greys to stand apart.
final darkTheme = _lines(
  ThemeData(
    colorScheme: ColorScheme.fromSeed(seedColor: _seed, brightness: Brightness.dark).copyWith(surface: Colors.black),
    scaffoldBackgroundColor: Colors.black,
    fontFamily: 'Inter',
  ),
);

/// One line colour for dividers and the to-do tree lines: half the outline over the page, made opaque (where strokes
/// meet they would otherwise add up to a darker spot). Read it as `Theme.of(context).dividerColor`.
ThemeData _lines(ThemeData t) {
  final line = Color.alphaBlend(t.colorScheme.outlineVariant.withValues(alpha: 0.5), t.scaffoldBackgroundColor);
  return t.copyWith(dividerColor: line, dividerTheme: t.dividerTheme.copyWith(color: line), chipTheme: _chips(t.colorScheme));
}

/// The app's one chip look, for every Material chip (Filter/Choice/Action/Input): a borderless pill on a soft fill,
/// selection shown by the fill alone (no checkmark). Chips take it from here; do not restyle them per screen.
ChipThemeData _chips(ColorScheme c) => ChipThemeData(
  shape: const StadiumBorder(),
  side: BorderSide.none,
  backgroundColor: c.surfaceContainerHigh,
  selectedColor: c.primaryContainer,
  showCheckmark: false,
  deleteIconColor: c.onSurfaceVariant,
);
