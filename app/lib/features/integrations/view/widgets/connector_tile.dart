import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../l10n/l10n.dart';
import '../../../todo/view/widgets/info_chip.dart';
import '../../data/connectors_repository.dart';

/// Asset keys the app ships a logo for; another catalog icon falls back to a Tabler glyph.
const _logos = {
  'calendar', 'sheets', 'docs', 'drive', 'forms', 'gmail', // Google's branding assets
  // each service's own app icon (its site's favicon; Linear's apple-touch-icon), 192 px
  'notion', 'linear', 'monday', 'figma', 'canva', 'vercel', 'stripe', 'hex', 'amplitude',
};

/// A connector's logo asset for its catalog [icon] key, or null when the app has none.
String? connectorLogo(String icon) => _logos.contains(icon) ? 'assets/integrations/$icon.png' : null;

IconData _groupIcon(String group) => switch (group) {
  'productivity' => TablerIcons.briefcase,
  'creative' => TablerIcons.palette,
  'lifestyle' => TablerIcons.heart,
  'developer' => TablerIcons.code,
  'custom' => TablerIcons.server,
  _ => TablerIcons.plug,
};

/// The user-facing name of a catalog group (contract order: productivity, creative, lifestyle, developer, custom).
String connectorGroupName(AppLocalizations l10n, String group) => switch (group) {
  'productivity' => l10n.connectorsGroupProductivity,
  'creative' => l10n.connectorsGroupCreative,
  'lifestyle' => l10n.connectorsGroupLifestyle,
  'developer' => l10n.connectorsGroupDeveloper,
  'custom' => l10n.connectorsGroupCustom,
  _ => l10n.connectorsGroupProductivity,
};

/// A contract error code as the user reads it; nothing technical reaches the screen.
String connectorsErrorText(AppLocalizations l10n, String code) => switch (code) {
  'private_address' => l10n.connectorsErrorPrivateAddress,
  'insecure_url' => l10n.connectorsErrorInsecureUrl,
  'not_mcp' => l10n.connectorsErrorNotMcp,
  'unreachable' => l10n.connectorsErrorUnreachable,
  'limit' => l10n.connectorsErrorLimit,
  'exists' => l10n.connectorsErrorExists,
  'not_found' => l10n.connectorsErrorNotFound,
  'needs_reconnect' => l10n.connectorsErrorNeedsReconnect,
  'timeout' => l10n.connectorsErrorTimeout,
  'unknown_tool' => l10n.connectorsErrorUnknownTool,
  _ => l10n.connectorsErrorGeneric,
};

/// The connector's logo inside the app's tool-icon look: the shipped asset, else a group glyph on a soft tile.
class ConnectorIcon extends StatelessWidget {
  const ConnectorIcon({super.key, required this.connector, this.size = 44});
  final Connector connector;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final logo = connectorLogo(connector.icon);
    return SizedBox.square(
      dimension: size,
      child: Center(
        child: logo != null
            // app icons are squares: rounded like the phone draws them
            ? ClipRRect(
                borderRadius: BorderRadius.circular(size * 0.18),
                child: Image.asset(logo, width: size * 0.8, height: size * 0.8, filterQuality: FilterQuality.medium),
              )
            : Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: t.colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  _groupIcon(connector.group),
                  size: size * 0.5,
                  color: t.colorScheme.onSurfaceVariant,
                  semanticLabel: connector.name,
                ),
              ),
      ),
    );
  }
}

/// The connector's state on the app's one chip look: connected, needs reconnecting, a problem, or not connected.
class ConnectorStateChip extends StatelessWidget {
  const ConnectorStateChip({super.key, required this.state});
  final ConnectorState state;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final chip = switch (state) {
      ConnectorState.connected => InfoChip(
        icon: TablerIcons.circleCheck,
        text: l10n.connectorsStateConnected,
        color: scheme.primary,
      ),
      ConnectorState.reconnect => InfoChip(
        icon: TablerIcons.alertTriangle,
        text: l10n.integrationsStateReconnect,
        color: scheme.error,
      ),
      ConnectorState.error => InfoChip(
        icon: TablerIcons.alertCircle,
        text: l10n.connectorsStateError,
        color: scheme.error,
      ),
      ConnectorState.available => InfoChip(icon: TablerIcons.plus, text: l10n.connectorsStateAvailable),
    };
    // InfoChip keeps its natural width; very large text shrinks it to the space instead of overflowing
    return FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: chip);
  }
}

/// One connector card: logo, name, its group and state; opens the connector's page.
class ConnectorTile extends StatelessWidget {
  const ConnectorTile({super.key, required this.connector, required this.onTap});
  final Connector connector;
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
              ConnectorIcon(connector: connector),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(connector.name, style: t.textTheme.titleSmall),
                    const SizedBox(height: 2),
                    Text(
                      connector.account ?? connectorGroupName(l10n, connector.group),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 10),
                    ConnectorStateChip(state: connector.state),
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

/// The full-width tile under the catalog that opens the add-server sheet.
class AddConnectorTile extends StatelessWidget {
  const AddConnectorTile({super.key, required this.onTap});
  final VoidCallback onTap;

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
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: t.colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(TablerIcons.server, size: 22, color: t.colorScheme.onSurfaceVariant),
              ),
              Expanded(child: Text(context.l10n.connectorsAddServer, style: t.textTheme.titleSmall)),
              Icon(TablerIcons.chevronRight, size: 18, color: t.colorScheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}
