// flutter_quill's button styles are package:flutter's (deprecated) Material types
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as fm;
import 'package:flutter_quill/flutter_quill.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/l10n.dart';

/// The note editor's format bar, full width in the to-do cards' colour (a Material 3 card's default): only what
/// markdown keeps. The formats scroll sideways under faded edges, heading picker first; undo and redo stay put on the
/// right, outside the scrolling part, so nothing slides under them.
class NoteToolbar extends StatelessWidget {
  const NoteToolbar({super.key, required this.controller, required this.onImage});
  final QuillController controller;

  /// The image button: pick one, store it, put it in the note.
  final VoidCallback onImage;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final idle = scheme.onSurfaceVariant.withValues(alpha: 0.6);
    // 100% active (primary, no filled button), 60% available, 20% unavailable (undo with nothing to undo):
    // primary and the usual grey are about as light, so the others are dimmed
    final base = QuillToolbarBaseButtonOptions(
      iconTheme: QuillIconTheme(
        iconButtonUnselectedData: IconButtonData(
          style: fm.IconButton.styleFrom(foregroundColor: idle, disabledForegroundColor: scheme.onSurface.withValues(alpha: 0.2)),
        ),
        iconButtonSelectedData: IconButtonData(
          style: fm.IconButton.styleFrom(backgroundColor: Colors.transparent, foregroundColor: scheme.primary),
        ),
      ),
    );
    Widget toggle(Attribute<dynamic> a) => QuillToolbarToggleStyleButton(attribute: a, controller: controller, baseOptions: base);

    return ColoredBox(
      color: scheme.surfaceContainerLow,
      child: Row(
        children: [
          Expanded(
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (r) => const LinearGradient(
                colors: [Colors.transparent, Colors.black, Colors.black, Colors.transparent],
                stops: [0, 0.06, 0.94, 1],
              ).createShader(r),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    QuillToolbarSelectHeaderStyleDropdownButton(
                      controller: controller,
                      baseOptions: base,
                      // the app's button label style (quill's own is a 13 px body style)
                      options: QuillToolbarSelectHeaderStyleDropdownButtonOptions(
                        textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(color: idle),
                      ),
                    ),
                    toggle(Attribute.bold),
                    toggle(Attribute.italic),
                    toggle(Attribute.strikeThrough),
                    toggle(Attribute.inlineCode),
                    toggle(Attribute.ol),
                    toggle(Attribute.ul),
                    QuillToolbarToggleCheckListButton(controller: controller, baseOptions: base),
                    toggle(Attribute.blockQuote),
                    QuillToolbarLinkStyleButton(controller: controller, baseOptions: base),
                    QuillToolbarIconButton(
                      tooltip: context.l10n.notesImage,
                      icon: const Icon(Icons.image_outlined),
                      isSelected: false,
                      iconTheme: base.iconTheme,
                      onPressed: onImage,
                    ),
                  ],
                ),
              ),
            ),
          ),
          QuillToolbarHistoryButton(isUndo: true, controller: controller, baseOptions: base),
          QuillToolbarHistoryButton(isUndo: false, controller: controller, baseOptions: base),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}
