// flutter_quill (the note editor) is built on package:flutter's Material, which the app (on material_ui) does not
// provide. Without these it falls back to the light theme (its disabled undo/redo were dark on dark) and its
// text-selection menu fails ("No MaterialLocalizations found"). Both sit at the app's root: that menu is drawn in
// the navigator's overlay, above any page.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as fm;
import 'package:flutter_quill/flutter_quill.dart' show FlutterQuillLocalizations;
import 'package:material_ui/material_ui.dart';

/// For `MaterialApp.localizationsDelegates`.
const flutterMaterialDelegates = <LocalizationsDelegate<Object>>[
  fm.DefaultMaterialLocalizations.delegate,
  FlutterQuillLocalizations.delegate,
];

/// For `MaterialApp.builder`: the app's current theme, also as package:flutter's.
Widget withFlutterMaterial(BuildContext context, Widget child) =>
    fm.Theme(data: _flutterTheme(Theme.of(context)), child: child);

/// The app's theme in package:flutter's Material types.
fm.ThemeData _flutterTheme(ThemeData t) {
  final c = t.colorScheme;
  return fm.ThemeData(
    fontFamily: 'Inter',
    colorScheme: fm.ColorScheme(
      brightness: c.brightness,
      primary: c.primary,
      onPrimary: c.onPrimary,
      primaryContainer: c.primaryContainer,
      onPrimaryContainer: c.onPrimaryContainer,
      secondary: c.secondary,
      onSecondary: c.onSecondary,
      secondaryContainer: c.secondaryContainer,
      onSecondaryContainer: c.onSecondaryContainer,
      tertiary: c.tertiary,
      onTertiary: c.onTertiary,
      error: c.error,
      onError: c.onError,
      surface: c.surface,
      onSurface: c.onSurface,
      onSurfaceVariant: c.onSurfaceVariant,
      surfaceContainerLowest: c.surfaceContainerLowest,
      surfaceContainerLow: c.surfaceContainerLow,
      surfaceContainer: c.surfaceContainer,
      surfaceContainerHigh: c.surfaceContainerHigh,
      surfaceContainerHighest: c.surfaceContainerHighest,
      outline: c.outline,
      outlineVariant: c.outlineVariant,
      inverseSurface: c.inverseSurface,
      onInverseSurface: c.onInverseSurface,
      inversePrimary: c.inversePrimary,
      shadow: c.shadow,
      scrim: c.scrim,
      surfaceTint: c.surfaceTint,
    ),
  );
}
