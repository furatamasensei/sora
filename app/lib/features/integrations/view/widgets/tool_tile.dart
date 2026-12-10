import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../l10n/l10n.dart';
import '../../../todo/view/widgets/info_chip.dart';
import '../../data/integrations_repository.dart';
import '../tool_texts.dart';

/// The product's own logo (Google's branding assets): the tool reads at a glance as the app the user knows.
String integrationLogo(String id) => switch (id) {
  'calendar' || 'sheets' || 'docs' || 'drive' || 'forms' || 'slides' => 'assets/integrations/$id.png',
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
      child: Image.asset(
        integrationLogo(id),
        width: size * 0.8,
        height: size * 0.8,
        cacheWidth: (size * 0.8 * (MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0)).round().clamp(32, 512),
        filterQuality: FilterQuality.medium,
      ),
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

/// An installed plugin's card ends in the Install button, greyed out and saying it is installed.
class InstalledButton extends StatelessWidget {
  const InstalledButton({super.key});

  @override
  Widget build(BuildContext context) =>
      FilledButton.tonal(onPressed: null, child: Text(context.l10n.integrationsStateInstalled));
}

/// One card of the Integrasi page in one row: logo, name and one line under it, then an Install button (installs
/// right there; the card itself opens its page) or, once installed, its state.
class IntegrationCard extends StatelessWidget {
  const IntegrationCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.onInstall,
    this.installing = false,
    this.state,
  });
  final Widget icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  /// Installs without opening the page; null opens the page instead (where installing can't happen here).
  final VoidCallback? onInstall;

  /// The install is under way: the button waits with a spinner.
  final bool installing;

  /// The installed (or broken) state; null shows the Install button.
  final Widget? state;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            spacing: 14,
            children: [
              icon,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: t.textTheme.titleSmall),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              // flush with the card's end; very large text shrinks it into at most 40 % of the row instead of pushing past
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.4),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerEnd,
                  child:
                      state ??
                      FilledButton.tonal(
                        onPressed: installing ? null : onInstall ?? onTap,
                        child: installing
                            ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : Text(context.l10n.integrationsStateInstall),
                      ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One tool card; opens the tool's page, its button installs it.
class ToolTile extends StatelessWidget {
  const ToolTile({super.key, required this.tool, required this.onTap, this.onInstall, this.installing = false});
  final IntegrationTool tool;
  final VoidCallback onTap;
  final VoidCallback? onInstall;
  final bool installing;

  @override
  Widget build(BuildContext context) => IntegrationCard(
    icon: ToolIcon(id: tool.id),
    title: context.l10n.toolName(tool.id),
    subtitle: context.l10n.toolDescription(tool.id),
    onTap: onTap,
    onInstall: onInstall,
    installing: installing,
    state: tool.needsReconnect
        ? IntegrationStateChip(tool: tool)
        : tool.installed
        ? const InstalledButton()
        : null,
  );
}
