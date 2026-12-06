import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../core/widgets/group_card.dart';
import '../../../../l10n/l10n.dart';
import '../tool_texts.dart';

/// What a plugin is for, in a paragraph, and three things to ask Sora with it: shown whether or not it is installed.
class PluginAbout extends StatelessWidget {
  const PluginAbout({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final about = l10n.pluginAbout(id);
    if (about == null) return const SizedBox.shrink();
    final (story, asks) = about;
    final t = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(story, style: t.textTheme.bodyMedium),
        const SizedBox(height: 16),
        GroupCard(
          label: l10n.pluginAskLabel,
          children: [
            for (final ask in asks)
              ListTile(
                leading: Icon(TablerIcons.message, size: 20, color: t.colorScheme.primary),
                title: Text(ask),
              ),
          ],
        ),
      ],
    );
  }
}
