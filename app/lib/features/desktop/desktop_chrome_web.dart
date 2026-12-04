import 'package:material_ui/material_ui.dart';

import '../assistant/engine/engine.dart';

/// A browser has no window frame of its own to replace: the app's own UI fills the tab.
class DesktopChrome extends StatelessWidget {
  const DesktopChrome({super.key, required this.engine, required this.child});
  final Engine engine;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}
