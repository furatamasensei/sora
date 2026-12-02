import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../l10n/l10n.dart';
import '../../data/integrations_repository.dart';
import '../tool_texts.dart';

/// The tool's icon in the marketplace.
IconData integrationIcon(String id) => switch (id) {
  'calendar' => TablerIcons.calendarEvent,
  'sheets' => TablerIcons.table,
  'docs' => TablerIcons.fileText,
  'drive' => TablerIcons.brandGoogleDrive,
  _ => TablerIcons.mail,
};

/// The state chip: not installed / installed / needs reconnecting.
class IntegrationStateChip extends StatelessWidget {
  const IntegrationStateChip({super.key, required this.tool});
  final IntegrationTool tool;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final label = tool.needsReconnect
        ? l10n.integrationsStateReconnect
        : tool.installed
        ? l10n.integrationsStateInstalled
        : l10n.integrationsStateInstall;
    return Chip(label: Text(label), visualDensity: VisualDensity.compact, materialTapTargetSize: MaterialTapTargetSize.shrinkWrap);
  }
}

/// One tool in the list: icon, name, one-line description and its state; opens the tool's page.
class ToolTile extends StatelessWidget {
  const ToolTile({super.key, required this.tool, required this.onTap});
  final IntegrationTool tool;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final l10n = context.l10n;
    return ListTile(
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
      contentPadding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      leading: CircleAvatar(backgroundColor: t.colorScheme.secondaryContainer, child: Icon(integrationIcon(tool.id), size: 20)),
      title: Text(l10n.toolName(tool.id), style: t.textTheme.titleSmall),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 2),
          Text(l10n.toolDescription(tool.id), style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 6),
          Align(alignment: Alignment.centerLeft, child: IntegrationStateChip(tool: tool)),
        ],
      ),
      trailing: const Icon(TablerIcons.chevronRight, size: 18),
      onTap: onTap,
    );
  }
}
