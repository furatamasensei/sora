import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../l10n/l10n.dart';
import '../../data/todo_item.dart';
import 'attachment_chip.dart';
import 'chip_row.dart';
import 'creator_chip.dart';
import 'due_chips.dart';
import 'marquee_text.dart';
import 'tag_chip.dart';

/// One item under its list, in its own card: round check box like the list's, text (struck through when done) and due
/// date. A tap opens its actions; a long press edits the text in place (Enter applies, a tap elsewhere cancels); the
/// handle at the end drags it to reorder.
class TodoItemTile extends StatefulWidget {
  const TodoItemTile({
    super.key,
    required this.item,
    required this.index,
    required this.editing,
    required this.onToggle,
    required this.onTap,
    required this.onEditMode,
    required this.onRename,
    this.tagColors = const {},
    this.showHandle = true,
    this.progress,
    this.progressColor,
    this.progressLabel,
    this.onLongPress,
    this.onFold,
    this.onOpenAttachment,
    this.onRemoveAttachment,
  });
  final TodoItem item;

  /// Its place in the list, for the reorder handle.
  final int index;
  final bool editing;
  final VoidCallback onToggle, onTap, onEditMode;
  final ValueChanged<String> onRename;

  /// Every known tag's colour, for the tags under the text.
  final Map<String, String> tagColors;

  /// False for subtasks: only top-level tasks are dragged.
  final bool showHandle;

  /// A task that owns subtasks shows their progress like a list does.
  final double? progress;
  final Color? progressColor;
  final String? progressLabel;

  /// A tap on the progress ring shows or hides the subtasks.
  final VoidCallback? onFold;

  /// A tap on an attachment chip opens it; a long press removes it.
  final ValueChanged<TodoAttachment>? onOpenAttachment, onRemoveAttachment;

  /// Replaces the long press's in-place edit (a task with subtasks: tap folds, long press opens its actions).
  final VoidCallback? onLongPress;

  @override
  State<TodoItemTile> createState() => _TodoItemTileState();
}

class _TodoItemTileState extends State<TodoItemTile> {
  late final _text = TextEditingController(text: widget.item.text);

  @override
  void didUpdateWidget(TodoItemTile old) {
    super.didUpdateWidget(old);
    if (widget.editing && !old.editing) _text.text = widget.item.text; // each edit starts from the current text
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final due = item.done ? null : dueColor(item.due);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        // like the list's: check box at start 1, its box 16 inside the card
        contentPadding: const EdgeInsetsDirectional.only(start: 1, end: 4),
        // the box's 15 px inset on its right too: gap 1 leaves 16 between box and text, like the card's padding
        horizontalTitleGap: 1,
        leading: Checkbox(
          shape: const CircleBorder(),
          value: item.children.isEmpty ? item.done : item.done && item.children.every((c) => c.done),
          onChanged: (_) => widget.onToggle(),
          // a task closing in on its due date takes that colour: amber near, red on the day.
          // Only the unchecked ring uses it; a checked box keeps the normal fill.
          fillColor: due == null
              ? null
              : WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? due : Colors.transparent),
          side: due == null ? null : BorderSide(color: due, width: 2),
        ),
        title: widget.editing
            ? TextField(
                controller: _text,
                autofocus: true,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration.collapsed(hintText: context.l10n.todoTask),
                onSubmitted: widget.onRename,
                onTapOutside: (_) => widget.onEditMode(),
              )
            : MarqueeText(item.text, style: item.done ? const TextStyle(decoration: TextDecoration.lineThrough) : null),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 2),
          child: ChipRow(
            children: [
              CreatorChip(by: item.by),
              if (item.due != null) DueChips(due: item.due!, hasTime: item.dueHasTime, done: item.done),
              for (final t in item.tags) TagChip(t, color: widget.tagColors[t]),
              for (final a in item.attachments)
                AttachmentChip(
                  a,
                  onTap: () => widget.onOpenAttachment?.call(a),
                  onLongPress: () => widget.onRemoveAttachment?.call(a),
                ),
            ],
          ),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.progress != null)
              // the ring folds the subtasks; its target grows left and up/down only (48 tall), so the ring stays
              // where the list card's ring is
              Semantics(
                button: true,
                label: context.l10n.todoShowSubtasks,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onFold,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 8, top: 15, bottom: 15),
                    child: SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                        value: widget.progress,
                        strokeWidth: 3,
                        strokeCap: StrokeCap.round,
                        color: widget.progressColor,
                        semanticsLabel: widget.progressLabel,
                        backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
                      ),
                    ),
                  ),
                ),
              ),
            if (widget.showHandle)
              ReorderableDragStartListener(
                index: widget.index,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  // a quiet handle: the same colour as the tree lines
                  child: Icon(TablerIcons.gripVertical, color: Theme.of(context).colorScheme.outlineVariant),
                ),
              ),
          ],
        ),
        onTap: widget.editing ? null : widget.onTap,
        onLongPress: widget.onLongPress ?? widget.onEditMode,
      ),
    );
  }
}
