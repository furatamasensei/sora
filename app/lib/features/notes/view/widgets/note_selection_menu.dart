import 'package:flutter_quill/flutter_quill.dart' show QuillRawEditorState;
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/l10n.dart';

/// The note editor's text-selection menu in the app's look, in Indonesian: the editor's own actions (cut, copy,
/// paste, select all…) on a raised surface by the selection.
Widget noteSelectionMenu(BuildContext context, QuillRawEditorState state) {
  final anchors = state.contextMenuAnchors;
  final items = [for (final i in state.contextMenuButtonItems) if (_label(context, i) != null) i];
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
                  child: Text(_label(context, i)!),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

String? _label(BuildContext context, ContextMenuButtonItem i) =>
    i.label ??
    switch (i.type) {
      ContextMenuButtonType.cut => context.l10n.notesMenuCut,
      ContextMenuButtonType.copy => context.l10n.notesMenuCopy,
      ContextMenuButtonType.paste => context.l10n.notesMenuPaste,
      ContextMenuButtonType.selectAll => context.l10n.notesMenuSelectAll,
      ContextMenuButtonType.delete => context.l10n.notesDelete,
      ContextMenuButtonType.share => context.l10n.notesMenuShare,
      ContextMenuButtonType.searchWeb => context.l10n.notesMenuSearchWeb,
      ContextMenuButtonType.lookUp => context.l10n.notesMenuLookUp,
      _ => null,
    };
