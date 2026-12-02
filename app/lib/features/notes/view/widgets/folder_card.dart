import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../l10n/l10n.dart';

/// A folder in the notes grid, in the note card's style: its icon, name and what it holds; its colour on the icon and
/// as a light tint, a star when starred.
class FolderCard extends StatelessWidget {
  const FolderCard({
    super.key,
    required this.name,
    required this.folders,
    required this.notes,
    required this.onTap,
    this.color,
    this.starred = false,
  });
  final String name;
  final int folders;
  final int notes;
  final VoidCallback onTap;
  final Color? color;
  final bool starred;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final holds = [
      if (folders > 0) context.l10n.notesFolderCountFolders(folders),
      if (notes > 0 || folders == 0) context.l10n.notesFolderCountNotes(notes),
    ].join(' · ');
    final tint = color;
    return Card(
      margin: EdgeInsets.zero,
      color: tint == null ? null : Color.alphaBlend(tint.withValues(alpha: 0.14), scheme.surfaceContainerLow),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(TablerIcons.folderFilled, color: tint ?? scheme.primary, size: 28),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name.isEmpty ? context.l10n.notesUntitled : name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(holds, style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
              if (starred) Padding(padding: const EdgeInsets.only(left: 8), child: Icon(TablerIcons.starFilled, size: 16, color: tint ?? scheme.primary)),
            ],
          ),
        ),
      ),
    );
  }
}
