import 'package:material_ui/material_ui.dart';

/// The three window widths the app designs for. No per-OS branch: a desktop is one UI on every system.
enum WindowSize {
  compact,
  medium,
  expanded;

  /// compact under 600 dp, medium 600-1023, expanded from 1024.
  static WindowSize of(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return width < 600 ? compact : width < 1024 ? medium : expanded;
  }
}
