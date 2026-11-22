import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../data/todo_item.dart';
import 'attachment_chip.dart';

/// A task's attachments as one row of compact cards (a preview over the file's icon and name), scrolling sideways,
/// and a last card to add one. A tap opens, a long press removes.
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
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    // the page's 16 edge, and room to scroll past the last card
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final a in attachments) ...[
          AttachmentTile(a, preview: preview, onTap: () => onOpen(a), onLongPress: () => onRemove(a)),
          const SizedBox(width: 8),
        ],
        _AddTile(onTap: onAdd),
      ],
    ),
  );
}

const _tileWidth = 112.0, _previewHeight = 56.0, _nameHeight = 26.0;

class AttachmentTile extends StatelessWidget {
  const AttachmentTile(this.attachment, {super.key, required this.preview, required this.onTap, required this.onLongPress});
  final TodoAttachment attachment;
  final Future<Uint8List?> Function(TodoAttachment) preview;
  final VoidCallback onTap, onLongPress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final icon = attachmentIcon(attachment);
    final image = !attachment.isLink && (attachment.mime ?? '').startsWith('image/');
    Widget fallback() => ColoredBox(
      color: scheme.surfaceContainerHigh,
      child: Center(child: Icon(icon, size: 24, color: scheme.onSurfaceVariant)),
    );
    return SizedBox(
      width: _tileWidth,
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: _previewHeight,
                child: !image
                    ? fallback()
                    : FutureBuilder<Uint8List?>(
                        future: preview(attachment),
                        builder: (_, s) => s.data == null ? fallback() : Image.memory(s.data!, fit: BoxFit.cover),
                      ),
              ),
              SizedBox(
                height: _nameHeight,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      Icon(icon, size: 12, color: scheme.onSurfaceVariant),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(attachment.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelSmall),
                      ),
                    ],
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

class _AddTile extends StatelessWidget {
  const _AddTile({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: _tileWidth,
      // the same height as an attachment card: preview + name row
      height: _previewHeight + _nameHeight,
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        color: scheme.surfaceContainerLow,
        child: InkWell(
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(TablerIcons.paperclip, size: 20, color: scheme.onSurfaceVariant),
              const SizedBox(height: 4),
              Text('Tambah', style: Theme.of(context).textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
            ],
          ),
        ),
      ),
    );
  }
}
