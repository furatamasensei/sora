import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../core/layout/adaptive_sheet.dart';
import '../../../../core/widgets/dialogs.dart';
import '../../../../l10n/l10n.dart';
import '../../bloc/todo_lists_cubit.dart';
import 'chip_row.dart';
import 'tag_chip.dart';

/// One add-task row: a card with the check box, the text field, and — once it is in use — due date,
/// time and tag chips. Used for a list's tasks and for a new parent list alike.
class AddTaskCard extends StatefulWidget {
  const AddTaskCard({
    super.key,
    required this.tags,
    required this.onSubmit,
    this.hint,
    this.margin = EdgeInsets.zero,
  });

  /// Every known tag and its colour.
  final Map<String, String> tags;

  /// The text, due (with time when [withTime]), and tag names chosen.
  final void Function(String text, DateTime? due, bool withTime, List<String> tags) onSubmit;

  /// What the empty field says; null for the usual "add" wording.
  final String? hint;
  final EdgeInsetsGeometry margin;

  @override
  State<AddTaskCard> createState() => _AddTaskCardState();
}

class _AddTaskCardState extends State<AddTaskCard> {
  final _add = TextEditingController();
  final _addFocus = FocusNode();

  DateTime? _due;
  bool _dueHasTime = false;
  final _draftTags = <String>{};

  /// A picker or dialog is open: the card must not fold away under it.
  bool _picking = false;

  @override
  void initState() {
    super.initState();
    _addFocus.addListener(_refresh);
  }

  @override
  void dispose() {
    _addFocus.removeListener(_refresh);
    _addFocus.dispose();
    _add.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  /// Open while in use, or while it holds something.
  bool get _draft => _picking || _addFocus.hasFocus || _add.text.trim().isNotEmpty || _due != null || _draftTags.isNotEmpty;

  /// Shows a picker/dialog without folding the card away.
  Future<T?> _whilePicking<T>(Future<T?> Function() show) async {
    setState(() => _picking = true);
    final r = await show();
    if (mounted) setState(() => _picking = false);
    return r;
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  /// The day as the language writes it: "2/12/2026" / "12/2/2026".
  static String _date(BuildContext context, DateTime d) =>
      DateFormat.yMd(Localizations.localeOf(context).toLanguageTag()).format(d);

  static String _time(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';

  void _submit() {
    final text = _add.text.trim();
    if (text.isEmpty) return;
    widget.onSubmit(text, _due, _dueHasTime, _draftTags.where(widget.tags.containsKey).toList());
    _add.clear();
    _addFocus.unfocus();
    setState(() {
      _due = null;
      _dueHasTime = false;
      _draftTags.clear();
    });
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final day = await _whilePicking(
      () => showDatePicker(
        context: context,
        initialDate: _due ?? now,
        firstDate: DateTime(now.year - 1),
        lastDate: DateTime(now.year + 10),
      ),
    );
    if (day == null || !mounted) return;
    setState(() {
      _due = DateTime(day.year, day.month, day.day, _dueHasTime ? _due!.hour : 0, _dueHasTime ? _due!.minute : 0);
    });
  }

  Future<void> _pickTime() async {
    // a time needs a day: without one picked yet, it is today
    final due = _due ?? DateTime.now();
    final time = await _whilePicking(
      () => showTimePicker(
        context: context,
        initialTime: _dueHasTime ? TimeOfDay.fromDateTime(due) : const TimeOfDay(hour: 9, minute: 0),
      ),
    );
    if (time == null || !mounted) return;
    setState(() {
      _due = DateTime(due.year, due.month, due.day, time.hour, time.minute);
      _dueHasTime = true;
    });
  }

  Future<void> _pickTags() async {
    final chosen = await _whilePicking(() => showTagSheet(context, tags: widget.tags, selected: _draftTags));
    if (chosen == null || !mounted) return;
    setState(() {
      _draftTags
        ..clear()
        ..addAll(chosen);
    });
  }

  /// A chip's leading icon and name; the chip's own padding sets the outer edge.
  static Widget _chipLabel(ColorScheme scheme, IconData icon, String text) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 16, color: scheme.onSurfaceVariant),
      const SizedBox(width: 6),
      Text(text),
    ],
  );

  Widget _draftBar(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final quiet = TextStyle(color: scheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 8),
      child: ChipTheme(
        // the app's chip look (theme.dart), with the quieter label of a draft's details
        data: ChipTheme.of(context).copyWith(labelStyle: quiet),
        child: ChipRow(
          children: [
            InputChip(
              label: _chipLabel(scheme, TablerIcons.calendarEvent, _due == null ? l10n.todoDue : _date(context, _due!)),
              onPressed: _pickDate,
              onDeleted: _due == null
                  ? null
                  : () => setState(() {
                      _due = null;
                      _dueHasTime = false;
                    }),
            ),
            InputChip(
              label: _chipLabel(scheme, TablerIcons.clock, _dueHasTime ? _time(_due!) : l10n.todoTime),
              onPressed: _pickTime,
              onDeleted: _dueHasTime ? () => setState(() => _dueHasTime = false) : null,
            ),
            for (final name in _draftTags)
              GestureDetector(onTap: _pickTags, child: TagChip(name, color: widget.tags[name])),
            ActionChip(
              label: _chipLabel(
                scheme,
                Icons.sell_outlined,
                _draftTags.isEmpty ? l10n.todoTag : l10n.todoTagCount(_draftTags.length),
              ),
              onPressed: _pickTags,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Card(
    margin: widget.margin,
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          contentPadding: const EdgeInsetsDirectional.only(start: 1, end: 16),
          horizontalTitleGap: 1,
          leading: const Checkbox(shape: CircleBorder(), value: false, onChanged: null),
          title: TextField(
            controller: _add,
            focusNode: _addFocus,
            textInputAction: TextInputAction.done,
            // Enter saves a filled line (an empty one is ignored)
            onSubmitted: (_) => _submit(),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration.collapsed(hintText: widget.hint ?? context.l10n.todoAddHint),
          ),
        ),
        // the optional parts, shown while the row is in use
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeInOut,
          alignment: Alignment.topCenter,
          child: _draft ? _draftBar(context) : const SizedBox(width: double.infinity),
        ),
      ],
    ),
  );
}

/// The known tags as cards with round check boxes (the list's own look), multi-select.
/// Long-press a tag to recolour or delete it; "New tag" creates one. Null when cancelled.
Future<Set<String>?> showTagSheet(BuildContext context, {required Map<String, String> tags, required Set<String> selected}) {
  var known = {...tags};
  final chosen = {...selected};
  return showAdaptiveSheet<Set<String>>(
    context,
    builder: (_) => StatefulBuilder(
      builder: (sheet, setLocal) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 12, 4),
                child: Row(
                  children: [
                    Text(sheet.l10n.todoTag, style: Theme.of(sheet).textTheme.titleLarge),
                    const Spacer(),
                    TextButton(onPressed: () => Navigator.pop(sheet), child: Text(sheet.l10n.todoCancel)),
                  ],
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    if (known.isEmpty) Padding(padding: const EdgeInsets.all(8), child: Text(sheet.l10n.todoNoTags)),
                    for (final t in known.entries)
                      Card(
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          contentPadding: const EdgeInsetsDirectional.only(start: 1, end: 8),
                          horizontalTitleGap: 1,
                          leading: Checkbox(
                            shape: const CircleBorder(),
                            value: chosen.contains(t.key),
                            onChanged: (v) => setLocal(() => v == true ? chosen.add(t.key) : chosen.remove(t.key)),
                          ),
                          title: Text(t.key),
                          trailing: Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(color: tagColor(t.value), shape: BoxShape.circle),
                          ),
                          onTap: () => setLocal(() => chosen.contains(t.key) ? chosen.remove(t.key) : chosen.add(t.key)),
                          onLongPress: () async {
                            await showTagDialog(context, tag: MapEntry(t.key, t.value));
                            if (!sheet.mounted) return;
                            known = {...context.read<TodoListsCubit>().state.tags};
                            chosen.removeWhere((n) => !known.containsKey(n));
                            setLocal(() {});
                          },
                        ),
                      ),
                    Card(
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        leading: const Icon(Icons.sell_outlined),
                        title: Text(sheet.l10n.todoNewTag),
                        onTap: () async {
                          await showTagDialog(context);
                          if (!sheet.mounted) return;
                          known = {...context.read<TodoListsCubit>().state.tags};
                          setLocal(() {});
                        },
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(onPressed: () => Navigator.pop(sheet, {...chosen}), child: Text(sheet.l10n.todoSave)),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Creates a tag, or edits a known one (colour, and deleting it).
Future<void> showTagDialog(BuildContext context, {MapEntry<String, String>? tag}) async {
  final choice = await showDialog<_TagChoice>(context: context, builder: (_) => _TagDialog(tag: tag));
  if (choice == null || !context.mounted) return;
  final page = context.read<TodoListsCubit>();
  final l10n = context.l10n;
  if (choice.remove) {
    final sure = await confirm(
      context,
      title: l10n.todoDeleteTagTitle(tag!.key),
      body: l10n.todoDeleteTagBody,
    );
    if (!sure || !context.mounted) return;
    final ok = await page.deleteTag(tag.key);
    if (!ok && context.mounted) toast(context, l10n.todoSaveFailed);
    return;
  }
  final ok = tag == null ? await page.createTag(choice.name, choice.color) : await page.recolorTag(tag.key, choice.color);
  if (!ok && context.mounted) toast(context, l10n.todoSaveFailed);
}

/// The tag create/edit dialog. Owns its text field, so cancelling during the close animation is safe.
class _TagDialog extends StatefulWidget {
  const _TagDialog({this.tag});
  final MapEntry<String, String>? tag;

  @override
  State<_TagDialog> createState() => _TagDialogState();
}

class _TagDialogState extends State<_TagDialog> {
  late final _name = TextEditingController(text: widget.tag?.key ?? '');
  late String _color = widget.tag?.value ?? tagPalette.first;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    Navigator.pop(context, _TagChoice(name, _color));
  }

  @override
  Widget build(BuildContext context) {
    final tag = widget.tag;
    final scheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(tag == null ? l10n.todoNewTag : l10n.todoEditTag),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _name,
            autofocus: true,
            enabled: tag == null,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(hintText: l10n.todoTagName),
            onChanged: (_) => setState(() {}),
            // Enter saves the tag, like the button
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in tagPalette)
                InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => setState(() => _color = c),
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: tagColor(c),
                      shape: BoxShape.circle,
                      border: Border.all(color: _color == c ? scheme.onSurface : Colors.transparent, width: 2),
                    ),
                    child: _color == c ? const Icon(Icons.check, size: 18, color: Colors.white) : null,
                  ),
                ),
            ],
          ),
          if (tag != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => Navigator.pop(context, const _TagChoice.remove()),
                icon: const Icon(TablerIcons.trash),
                label: Text(l10n.todoDeleteTag),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.todoCancel)),
        FilledButton(
          onPressed: _name.text.trim().isEmpty ? null : _save,
          child: Text(l10n.todoSave),
        ),
      ],
    );
  }
}

/// What the tag dialog came back with.
class _TagChoice {
  const _TagChoice(this.name, this.color) : remove = false;
  const _TagChoice.remove() : name = '', color = '', remove = true;
  final String name, color;
  final bool remove;
}
