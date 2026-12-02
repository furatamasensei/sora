import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../../../l10n/l10n.dart';
import '../../data/todo_item.dart';
import 'attachment_grid.dart';
import 'link_card.dart';

/// What a task or a list is about and what comes with it, below its rows on its page: a divider, the description
/// (at least 150 tall, with cards for the links written in it), another divider, then the attachments. Both pages
/// use this one widget.
class DetailSections extends StatelessWidget {
  const DetailSections({
    super.key,
    required this.gapAbove,
    required this.desc,
    required this.onDesc,
    required this.attachments,
    required this.preview,
    required this.onOpen,
    required this.onRemove,
    required this.onAdd,
  });

  /// Space above the first divider, so with what the rows above already leave it is 16, like below it.
  final double gapAbove;
  final String desc;
  final ValueChanged<String> onDesc;
  final List<TodoAttachment> attachments;
  final Future<Uint8List?> Function(TodoAttachment) preview;

  /// Opens an attachment, or a link from the description (as a link attachment).
  final ValueChanged<TodoAttachment> onOpen, onRemove;
  final VoidCallback onAdd;

  static Widget _eyebrow(BuildContext context, String text) =>
      Text(text, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant));

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(padding: EdgeInsets.only(top: gapAbove, bottom: 16), child: const Divider(height: 1)),
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 150),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _eyebrow(context, context.l10n.todoDescSection),
              const SizedBox(height: 4),
              _Description(text: desc, onSave: onDesc),
              for (final u in linksIn(desc))
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: LinkCard(u, onTap: () => onOpen(TodoAttachment(url: u.toString(), name: u.host))),
                ),
            ],
          ),
        ),
      ),
      const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Divider(height: 1)),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: _eyebrow(context, context.l10n.todoAttachment)),
      Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 16),
        child: AttachmentGrid(attachments: attachments, preview: preview, onOpen: onOpen, onRemove: onRemove, onAdd: onAdd),
      ),
    ],
  );
}

/// The optional description: written in place, saved when the field is left.
class _Description extends StatefulWidget {
  const _Description({required this.text, required this.onSave});
  final String text;
  final ValueChanged<String> onSave;

  @override
  State<_Description> createState() => _DescriptionState();
}

class _DescriptionState extends State<_Description> {
  late final _text = TextEditingController(text: widget.text);
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus && _text.text.trim() != widget.text) widget.onSave(_text.text);
    });
  }

  @override
  void didUpdateWidget(_Description old) {
    super.didUpdateWidget(old);
    // a change from elsewhere (Sora, another device) shows unless it is being typed here
    if (widget.text != old.text && !_focus.hasFocus) _text.text = widget.text;
  }

  @override
  void dispose() {
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: TextField(
      controller: _text,
      focusNode: _focus,
      minLines: 1,
      maxLines: null,
      keyboardType: TextInputType.multiline,
      style: Theme.of(context).textTheme.bodyMedium,
      decoration: InputDecoration.collapsed(hintText: context.l10n.todoDescHint),
      onTapOutside: (_) => _focus.unfocus(),
    ),
  );
}
