import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import 'row_card.dart';

/// A link found in a task's description, as a compact card: the site, then the address; a tap opens it.
class LinkCard extends StatelessWidget {
  const LinkCard(this.url, {super.key, required this.onTap});
  final Uri url;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return RowCard(
      leading: Icon(TablerIcons.link, size: 18, color: muted),
      title: url.host,
      subtitle: url.toString(),
      trailing: Icon(TablerIcons.externalLink, size: 16, color: muted),
      onTap: onTap,
    );
  }
}
