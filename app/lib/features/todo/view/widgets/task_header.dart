import 'package:material_ui/material_ui.dart';

import '../../../../l10n/l10n.dart';

/// The top of a task's or a list's page, Notion-like: round check box, the title large (struck through when done) and
/// its chips below. With [onRename], a tap on the title edits it in place (Enter applies, a tap elsewhere cancels).
class TaskHeader extends StatefulWidget {
  const TaskHeader({super.key, required this.title, required this.done, required this.onToggle, required this.chips, this.onRename});
  final String title;
  final bool done;

  /// Null disables the check box (a list with nothing in it).
  final VoidCallback? onToggle;
  final List<Widget> chips;
  final ValueChanged<String>? onRename;

  @override
  State<TaskHeader> createState() => _TaskHeaderState();
}

class _TaskHeaderState extends State<TaskHeader> {
  bool _editing = false;
  late final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _apply(String v) {
    setState(() => _editing = false);
    final t = v.trim();
    if (t.isNotEmpty && t != widget.title) widget.onRename!(t);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.headlineSmall?.copyWith(decoration: widget.done ? TextDecoration.lineThrough : null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 16, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Checkbox(shape: const CircleBorder(), value: widget.done, onChanged: widget.onToggle == null ? null : (_) => widget.onToggle!()),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: _editing
                      ? TextField(
                          controller: _text,
                          autofocus: true,
                          style: style?.copyWith(decoration: TextDecoration.none),
                          textInputAction: TextInputAction.done,
                          decoration: InputDecoration.collapsed(hintText: context.l10n.todoTask),
                          onSubmitted: _apply,
                          onTapOutside: (_) => setState(() => _editing = false),
                        )
                      : GestureDetector(
                          onTap: widget.onRename == null
                              ? null
                              : () => setState(() {
                                  _text.text = widget.title;
                                  _editing = true;
                                }),
                          child: Text(widget.title, style: style),
                        ),
                ),
              ),
            ],
          ),
        ),
        // bottom 4 + the first row's top 4 = the 8 between task cards; the first row's tree line reaches up 4, so it
        // starts right under the chips instead of running into them
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Wrap(spacing: 6, runSpacing: 6, children: widget.chips),
        ),
      ],
    );
  }
}
