import 'package:flutter_quill/flutter_quill.dart' show QuillRawEditorState;
import 'package:material_ui/material_ui.dart';

/// The note editor's text-selection menu in the app's look, in Indonesian: the editor's own actions (cut, copy,
/// paste, select all…) on a raised surface by the selection.
Widget noteSelectionMenu(BuildContext context, QuillRawEditorState state) {
  final anchors = state.contextMenuAnchors;
  final items = [for (final i in state.contextMenuButtonItems) if (_label(i) != null) i];
  if (items.isEmpty) return const SizedBox.shrink();
  final scheme = Theme.of(context).colorScheme;
  return TextFieldTapRegion(
    child: CustomSingleChildLayout(
      // above the selection, or below it when there is no room
      delegate: TextSelectionToolbarLayoutDelegate(
        anchorAbove: anchors.primaryAnchor - const Offset(0, 8),
        anchorBelow: (anchors.secondaryAnchor ?? anchors.primaryAnchor) + const Offset(0, 8),
      ),
      child: Material(
        color: scheme.surfaceContainerHigh,
        elevation: 3,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final i in items)
                TextButton(
                  onPressed: i.onPressed,
                  style: TextButton.styleFrom(foregroundColor: scheme.onSurface, padding: const EdgeInsets.symmetric(horizontal: 12)),
                  child: Text(_label(i)!),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

String? _label(ContextMenuButtonItem i) =>
    i.label ??
    switch (i.type) {
      ContextMenuButtonType.cut => 'Potong',
      ContextMenuButtonType.copy => 'Salin',
      ContextMenuButtonType.paste => 'Tempel',
      ContextMenuButtonType.selectAll => 'Pilih semua',
      ContextMenuButtonType.delete => 'Hapus',
      ContextMenuButtonType.share => 'Bagikan',
      ContextMenuButtonType.searchWeb => 'Cari di web',
      ContextMenuButtonType.lookUp => 'Cari',
      _ => null,
    };
