import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../l10n/l10n.dart';
import '../../../todo/view/widgets/info_chip.dart';
import '../../data/integrations_repository.dart';
import '../tool_texts.dart';

/// The product's own logo (Google's branding assets): the tool reads at a glance as the app the user knows.
String integrationLogo(String id) => switch (id) {
  'calendar' || 'sheets' || 'docs' || 'drive' || 'forms' => 'assets/integrations/$id.png',
  _ => 'assets/integrations/gmail.png',
};

/// The tool's logo, [size] square.
class ToolIcon extends StatelessWidget {
  const ToolIcon({super.key, required this.id, this.size = 44});
  final String id;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: Center(
      // 192 px files: sharp up to 64 dp on a 3x screen
      child: Image.asset(integrationLogo(id), width: size * 0.8, height: size * 0.8, filterQuality: FilterQuality.medium),
    ),
  );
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
