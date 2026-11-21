import 'package:material_ui/material_ui.dart';

/// One device in the row at the bottom of the home page.
@immutable
class DeviceStatus {
  const DeviceStatus({required this.icon, required this.label, required this.on, this.detail});
  final IconData icon;
  final String label;
  final bool on;
  final String? detail;
}

/// A platform's own part of the settings page, after the shared sections.
@immutable
class SettingsSection {
  const SettingsSection(this.title, this.build);
  final String title;

  /// The section's rows; rebuilt whenever the engine notifies.
  final WidgetBuilder build;
}
