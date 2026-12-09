import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../l10n/l10n.dart';
import '../../data/todo_item.dart';
import 'attachment_chip.dart';
import 'row_card.dart';

/// A task's attachments as full-width compact cards, one under another (a small preview or the kind's icon, then the
/// name), and a last card to add one. A tap opens, a long press removes.
class AttachmentGrid extends StatelessWidget {
  const AttachmentGrid({
    super.key,
    required this.attachments,
    required this.preview,
    required this.onOpen,
    required this.onRemove,
    required this.onAdd,
  });
  final List<TodoAttachment> attachments;

  /// An image's bytes for its preview; null shows the kind's icon instead.
  final Future<Uint8List?> Function(TodoAttachment) preview;
  final ValueChanged<TodoAttachment> onOpen, onRemove;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final a in attachments) ...[
            AttachmentTile(a, preview: preview, onTap: () => onOpen(a), onLongPress: () => onRemove(a)),
            const SizedBox(height: 8),
          ],
          RowCard(
            leading: Icon(TablerIcons.paperclip, size: 18, color: muted),
            title: context.l10n.todoAddAttachment,
            onTap: onAdd,
          ),
        ],
      ),
    );
  }
}

/// What kind of file, as the card's second line.
String _kind(BuildContext context, TodoAttachment a) {
  final m = a.mime ?? '';
  if (a.isLink) return context.l10n.todoAttachmentLink;
  if (m == 'application/pdf') return context.l10n.todoAttachmentPdf;
  if (m.startsWith('image/')) return context.l10n.todoAttachmentImage;
  if (m.startsWith('audio/')) return context.l10n.todoAttachmentAudio;
  return context.l10n.todoAttachmentFile;
}

class AttachmentTile extends StatelessWidget {
  const AttachmentTile(this.attachment, {super.key, required this.preview, required this.onTap, required this.onLongPress});
  final TodoAttachment attachment;
  final Future<Uint8List?> Function(TodoAttachment) preview;
  final VoidCallback onTap, onLongPress;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final icon = Icon(attachmentIcon(attachment), size: 18, color: muted);
    final image = !attachment.isLink && (attachment.mime ?? '').startsWith('image/');
    return RowCard(
      // an image shows a small preview of itself; other files their kind's icon
      leading: !image
          ? icon
          : FutureBuilder<Uint8List?>(
              future: preview(attachment),
              builder: (_, s) => s.data == null
                  ? icon
                  : ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Image.memory(
                        s.data!,
                        width: 36,
                        height: 36,
                        fit: BoxFit.cover,
                        cacheWidth: (36 * (MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0)).round().clamp(36, 144),
                      ),
                    ),
            ),
      title: attachment.name,
      subtitle: _kind(context, attachment),
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }
}
