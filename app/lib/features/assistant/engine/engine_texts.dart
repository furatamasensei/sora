// The app's texts for engine code that has no BuildContext (the foreground-service notification, the status lines,
// the assistant card's own engine). The shell sets it on every build, so it follows the language picked in Settings.
import 'dart:ui' show PlatformDispatcher;

import 'package:material_ui/material_ui.dart';

import 'package:sora/app/flutter_material.dart' show appLocales;
import 'package:sora/l10n/l10n.dart';

AppLocalizations? _current;

set engineTexts(AppLocalizations l10n) => _current = l10n;

/// The user's language; before any page has built (first start), the device's language.
AppLocalizations get engineTexts =>
    _current ?? lookupAppLocalizations(basicLocaleListResolution(PlatformDispatcher.instance.locales, appLocales));

/// Keeps [engineTexts] on the language the app shows: it rebuilds when the language changes (Settings), wherever the
/// user is, so no page has to do it.
class EngineTextsScope extends StatelessWidget {
  const EngineTextsScope({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    engineTexts = context.l10n;
    return child;
  }
}
