import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../data/todo_item.dart';

/// An icon for an attachment's kind.
IconData attachmentIcon(TodoAttachment a) {
  final m = a.mime ?? '';
  if (a.isLink) return TablerIcons.link;
  if (m == 'application/pdf') return TablerIcons.fileTypePdf;
  if (m.startsWith('image/')) return TablerIcons.photo;
  if (m.startsWith('audio/')) return TablerIcons.music;
  return TablerIcons.file;
}

/// An attachment under a task, beside its tags: an icon for its kind and its name. A tap opens it, a long press
/// removes it.
class AttachmentChip extends StatelessWidget {
  const AttachmentChip(this.attachment, {super.key, required this.onTap, required this.onLongPress});
  final TodoAttachment attachment;
  final VoidCallback onTap, onLongPress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: 'Lampiran ${attachment.name}',
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(999)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(attachmentIcon(attachment), size: 12, color: scheme.onSurfaceVariant),
              const SizedBox(width: 4),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 140),
                child: Text(
                  attachment.name,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
