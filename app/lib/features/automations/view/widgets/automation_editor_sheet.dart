// Creating or editing one automation: its name, what Sora should do, the schedule and whether it runs.
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../core/widgets/edge_fade.dart';
import '../../../../core/widgets/dialogs.dart';
import '../../../../core/widgets/keyboard_inset.dart';
import '../../../../core/widgets/labeled_field.dart';
import '../../../../l10n/l10n.dart';
import '../../bloc/automations_cubit.dart';
import '../../data/automations_repository.dart';
import 'automation_texts.dart';

class AutomationEditorSheet extends StatefulWidget {
  const AutomationEditorSheet({super.key, required this.cubit, this.automation});

  final AutomationsCubit cubit;

  /// The automation being edited; null creates a new one.
  final Automation? automation;

  @override
  State<AutomationEditorSheet> createState() => _AutomationEditorSheetState();
}

class _AutomationEditorSheetState extends State<AutomationEditorSheet> {
  late final _name = TextEditingController(text: widget.automation?.name ?? '');
  late final _prompt = TextEditingController(text: widget.automation?.prompt ?? '');
  late AutomationKind _kind = widget.automation?.schedule.kind ?? AutomationKind.daily;
  late int _minuteOfDay = widget.automation?.schedule.minuteOfDay ?? 420;
  late final Set<int> _weekdays = {
    ...switch (widget.automation?.schedule.days) {
      final days? when days.isNotEmpty => days,
      _ => const [1],
    },
  };
  late int _day = widget.automation?.schedule.day ?? 1;
  late bool _enabled = widget.automation?.enabled ?? true;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _prompt.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _minuteOfDay ~/ 60, minute: _minuteOfDay % 60),
    );
    if (picked != null) setState(() => _minuteOfDay = picked.hour * 60 + picked.minute);
  }

  Future<void> _save() async {
    final l10n = context.l10n;
    final name = _name.text.trim();
    final prompt = _prompt.text.trim();
    if (name.isEmpty || prompt.isEmpty) {
      toast(context, l10n.automationsValidation);
      return;
    }
    final schedule = AutomationSchedule(
      kind: _kind,
      minuteOfDay: _minuteOfDay,
      days: switch (_kind) {
        AutomationKind.daily => const [],
        AutomationKind.weekly => (_weekdays.toList()..sort()),
        AutomationKind.monthly => [_day],
      },
    );
    setState(() => _saving = true);
    final r = await widget.cubit.save(
      id: widget.automation?.id,
      name: name,
      prompt: prompt,
      schedule: schedule,
      enabled: _enabled,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (r.ok) {
      Navigator.of(context).pop(true);
      return;
    }
    toast(context, r.status == 409 ? l10n.automationsLimit : l10n.automationsServerError);
  }

  Future<void> _delete() async {
    final l10n = context.l10n;
    final a = widget.automation!;
    final sure = await confirm(
      context,
      title: l10n.automationsDeleteConfirm(a.name),
      body: l10n.automationsDeleteConfirmBody,
    );
    if (!sure || !mounted) return;
    setState(() => _saving = true);
    final r = await widget.cubit.delete(a.id);
    if (!mounted) return;
    setState(() => _saving = false);
    if (r.ok) {
      Navigator.of(context).pop(true);
      return;
    }
    toast(context, l10n.automationsServerError);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: SafeArea(
        top: false,
        child: KeyboardInset(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: FadedScroll(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        widget.automation == null ? l10n.automationsNew : l10n.automationsEdit,
                        style: t.textTheme.titleLarge,
                      ),
                      const SizedBox(height: 16),
                      LabeledField(
                        label: l10n.automationsName,
                        child: TextField(
                          controller: _name,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: InputDecoration(hintText: l10n.automationsNameHint),
                        ),
                      ),
                      const SizedBox(height: 12),
                      LabeledField(
                        label: l10n.automationsPrompt,
                        child: TextField(
                          controller: _prompt,
                          minLines: 3,
                          maxLines: 5,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: InputDecoration(hintText: l10n.automationsPromptHint),
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        l10n.automationsSchedule,
                        style: t.textTheme.labelLarge?.copyWith(color: t.colorScheme.primary),
                      ),
                      const SizedBox(height: 8),
                      SegmentedButton<AutomationKind>(
                        showSelectedIcon: false,
                        segments: [
                          ButtonSegment(value: AutomationKind.daily, label: Text(l10n.automationsDaily)),
                          ButtonSegment(value: AutomationKind.weekly, label: Text(l10n.automationsWeekly)),
                          ButtonSegment(value: AutomationKind.monthly, label: Text(l10n.automationsMonthly)),
                        ],
                        selected: {_kind},
                        onSelectionChanged: (s) => setState(() => _kind = s.first),
                      ),
                      if (_kind == AutomationKind.weekly) ...[
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (var i = 0; i < 7; i++)
                              FilterChip(
                                label: Text(automationWeekdayLabel(context, i)),
                                selected: _weekdays.contains(i),
                                onSelected: (on) => setState(() => on ? _weekdays.add(i) : _weekdays.remove(i)),
                              ),
                          ],
                        ),
                      ],
                      if (_kind == AutomationKind.monthly) ...[
                        const SizedBox(height: 12),
                        LabeledField(
                          label: l10n.automationsDayOfMonth,
                          child: DropdownButtonFormField<int>(
                            initialValue: _day,
                            items: [for (var d = 1; d <= 31; d++) DropdownMenuItem(value: d, child: Text('$d'))],
                            onChanged: (d) => setState(() => _day = d ?? 1),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: Text(automationTimeLabel(context, _minuteOfDay), style: t.textTheme.titleMedium),
                          ),
                          OutlinedButton.icon(
                            onPressed: _pickTime,
                            icon: const Icon(TablerIcons.clock, size: 18),
                            label: Text(l10n.automationsTime),
                          ),
                        ],
                      ),
                      SwitchListTile(
                        value: _enabled,
                        onChanged: (on) => setState(() => _enabled = on),
                        contentPadding: EdgeInsets.zero,
                        title: Text(l10n.automationsEnabled),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(l10n.automationsSave),
                ),
              ),
              // deleting lives here too, so it is found without knowing the list's long press
              if (widget.automation != null)
                TextButton.icon(
                  onPressed: _saving ? null : _delete,
                  style: TextButton.styleFrom(foregroundColor: t.colorScheme.error),
                  icon: const Icon(TablerIcons.trash, size: 18),
                  label: Text(l10n.automationsDelete),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
