import 'package:material_ui/material_ui.dart';

const _seed = Color(0xFF8E7CC3);

final lightTheme = ThemeData(colorSchemeSeed: _seed, fontFamily: 'Inter');

/// AMOLED black background; raised surfaces (drawer, cards) keep the scheme's dark greys to stand apart.
final darkTheme = ThemeData(
  colorScheme: ColorScheme.fromSeed(seedColor: _seed, brightness: Brightness.dark).copyWith(surface: Colors.black),
  scaffoldBackgroundColor: Colors.black,
  fontFamily: 'Inter',
);
