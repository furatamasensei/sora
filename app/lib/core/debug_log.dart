// Debug builds only: what the owner did and what the app did about it, one line each, on the floating log panel
// (`core/widgets/debug_panel.dart` captures every `debugPrint`). Nothing here prints in a release build.
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// One line under [tag] (`nav`, `api`, `chat`, `user`); silent in a release build.
void debugLog(String tag, String message) {
  if (!kDebugMode) return;
  debugPrint('$tag ▸ $message');
}

/// [value] on one line, cut at [max] characters: a log line, not a transcript.
String debugShort(Object? value, {int max = 240}) {
  final flat = '${value ?? ''}'.replaceAll(RegExp(r'\s+'), ' ').trim();
  return flat.length > max ? '${flat.substring(0, max)}…' : flat;
}
/// The page the owner opened, on the debug log (`nav ▸ /library`); a debug build's page history.
class DebugNavObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    debugLog('nav', route.settings.name ?? '${route.runtimeType}');
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    debugLog('nav', 'back from ${route.settings.name ?? '${route.runtimeType}'}');
  }
}