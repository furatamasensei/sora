import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../l10n/l10n.dart';
import '../../data/todo_item.dart';
import 'info_chip.dart';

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
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: context.l10n.todoAttachmentSemantics(attachment.name),
    child: GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: InfoChip(icon: attachmentIcon(attachment), text: attachment.name, maxTextWidth: 140),
    ),
  );
}
