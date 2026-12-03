import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../l10n/l10n.dart';
import '../../../todo/view/widgets/info_chip.dart';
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

/// The product's own colour from Google's palette, so each tool reads at a glance.
Color integrationColor(String id) => switch (id) {
  'calendar' => const Color(0xFF1A73E8),
  'sheets' => const Color(0xFF0F9D58),
  'docs' => const Color(0xFF4285F4),
  'drive' => const Color(0xFFF29900),
  _ => const Color(0xFFEA4335),
};

/// The tool's icon on a rounded tile tinted with its colour.
class ToolIcon extends StatelessWidget {
  const ToolIcon({super.key, required this.id, this.size = 44});
  final String id;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = integrationColor(id);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color.withValues(alpha: dark ? 0.22 : 0.12), borderRadius: BorderRadius.circular(size * 0.3)),
      child: Icon(integrationIcon(id), size: size * 0.5, color: color),
    );
  }
}

/// The state: install / installed / needs reconnecting, on the app's one chip look.
class IntegrationStateChip extends StatelessWidget {
  const IntegrationStateChip({super.key, required this.tool});
  final IntegrationTool tool;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final chip = tool.needsReconnect
        ? InfoChip(icon: TablerIcons.alertTriangle, text: l10n.integrationsStateReconnect, color: scheme.error)
        : tool.installed
        ? InfoChip(icon: TablerIcons.circleCheck, text: l10n.integrationsStateInstalled, color: scheme.primary)
        : InfoChip(icon: TablerIcons.plus, text: l10n.integrationsStateInstall);
    // InfoChip keeps its natural width; very large text shrinks it to the space instead of overflowing
    return FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: chip);
  }
}

/// One tool card: icon, name, one-line description and its state; opens the tool's page.
class ToolTile extends StatelessWidget {
  const ToolTile({super.key, required this.tool, required this.onTap});
  final IntegrationTool tool;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final l10n = context.l10n;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            spacing: 14,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ToolIcon(id: tool.id),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l10n.toolName(tool.id), style: t.textTheme.titleSmall),
                    const SizedBox(height: 2),
                    Text(l10n.toolDescription(tool.id), style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                    const SizedBox(height: 10),
                    IntegrationStateChip(tool: tool),
                  ],
                ),
              ),
              Icon(TablerIcons.chevronRight, size: 18, color: t.colorScheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}
