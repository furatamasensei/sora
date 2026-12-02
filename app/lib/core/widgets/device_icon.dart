import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';

/// Device icon: full opacity = connected, faded = not.
class DeviceIcon extends StatelessWidget {
  const DeviceIcon({super.key, required this.icon, required this.label, required this.on, this.detail});
  final IconData icon;
  final String label;
  final bool on;
  final String? detail;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: '$label: ${on ? context.l10n.shellDeviceConnected : context.l10n.shellDeviceOffline}${detail == null ? '' : ' ($detail)'}',
    child: AnimatedOpacity(
      opacity: on ? 1 : 0.3,
      duration: const Duration(milliseconds: 200),
      child: Icon(icon, size: 20),
    ),
  );
}
