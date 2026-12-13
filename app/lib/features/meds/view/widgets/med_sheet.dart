import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../core/layout/adaptive_sheet.dart';
import '../../../../core/widgets/edge_fade.dart';
import '../../../../core/widgets/keyboard_inset.dart';
import '../../../../core/widgets/labeled_field.dart';
import '../../../../l10n/l10n.dart';
import '../../../agenda/view/widgets/calendar_grid.dart' show agendaShortDateLabel, agendaTimeLabel;
import '../../bloc/meds_cubit.dart';
import '../../data/med_days.dart';
import '../../data/medicine.dart';

/// Opens the form that adds a medicine (none given, starting on [day]) or edits one; the detail stays read only.
Future<void> openMedSheet(BuildContext context, MedsCubit cubit, {Medicine? medicine, DateTime? day}) {
  final start = day ?? DateTime.now();
  final today = DateTime(start.year, start.month, start.day);
  return showAdaptiveSheet<void>(
    context,
    builder: (_) => _MedSheet(
      cubit: cubit,
      isNew: medicine == null,
      medicine:
          medicine ??
          Medicine(
            id: 'm${DateTime.now().millisecondsSinceEpoch}',
            name: '',
            amount: 1,
            unit: medUnits.first,
            slots: const [],
            start: today,
            end: today.add(const Duration(days: 6)),
          ),
    ),
  );
}

class _MedSheet extends StatefulWidget {
  const _MedSheet({required this.cubit, required this.medicine, required this.isNew});

  final MedsCubit cubit;
  final Medicine medicine;
  final bool isNew;

  @override
  State<_MedSheet> createState() => _MedSheetState();
}

class _MedSheetState extends State<_MedSheet> {
  late final _name = TextEditingController(text: widget.medicine.name);
  late final _amount = TextEditingController(text: _amountText(widget.medicine.amount));
  late String _unit = widget.medicine.unit;
  late final Map<String, TimeOfDay> _slots = {
    for (final slot in widget.medicine.slots)
      if (medParts.contains(slot.part)) slot.part: TimeOfDay(hour: slot.minutes ~/ 60, minute: slot.minutes % 60),
  };
  late DateTime _start = widget.medicine.start;
  late DateTime? _end = widget.medicine.end;
  String? _error;

  /// The document's amounts as a typed number: 1, 0.5, 10.
  static String _amountText(double v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';

  static TimeOfDay _defaultTime(String part) => switch (part) {
    'siang' => const TimeOfDay(hour: 12, minute: 0),
    'sore' => const TimeOfDay(hour: 16, minute: 0),
    'malam' => const TimeOfDay(hour: 20, minute: 0),
    _ => const TimeOfDay(hour: 7, minute: 0),
  };

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _pickTime(String part) async {
    final picked = await showTimePicker(context: context, initialTime: _slots[part] ?? _defaultTime(part));
    if (picked == null || !mounted) return;
    setState(() => _slots[part] = picked);
  }

  Future<void> _pickDate({required bool start}) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: start ? _start : _end ?? _start,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 5),
    );
    if (picked == null || !mounted) return;
    final day = DateTime(picked.year, picked.month, picked.day);
    setState(() {
      if (start) {
        _start = day;
        if (_end != null && _end!.isBefore(day)) _end = day;
      } else {
        _end = day;
      }
    });
  }

  void _save() {
    final l10n = context.l10n;
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = l10n.medsNameRequired);
      return;
    }
    final amount = double.tryParse(_amount.text.trim().replaceAll(',', '.'));
    if (amount == null || amount <= 0) {
      setState(() => _error = l10n.medsAmountInvalid);
      return;
    }
    // the server's rule: tablets and capsules come in quarters
    if ((_unit == 'tablet' || _unit == 'kapsul') && (amount * 4) % 1 != 0) {
      setState(() => _error = l10n.medsAmountQuarters);
      return;
    }
    if (_slots.isEmpty) {
      setState(() => _error = l10n.medsTimesRequired);
      return;
    }
    final next = widget.medicine.copyWith(
      name: name,
      amount: amount,
      unit: _unit,
      slots: [
        for (final part in medParts)
          if (_slots[part] case final time?) MedSlot(part: part, time: agendaTimeLabel(time.hour, time.minute)),
      ],
      start: _start,
      end: () => _end,
    );
    Navigator.pop(context);
    unawaited(widget.cubit.save(next));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final l10n = context.l10n;

    return KeyboardInset(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: FadedScroll(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(widget.isNew ? l10n.medsAdd : l10n.medsEdit, style: t.textTheme.titleLarge),
                  const SizedBox(height: 16),
                  LabeledField(
                    label: l10n.medsNameLabel,
                    child: TextField(controller: _name, textInputAction: TextInputAction.next),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 10,
                    children: [
                      Expanded(
                        child: LabeledField(
                          label: l10n.medsAmountLabel,
                          child: TextField(
                            controller: _amount,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          ),
                        ),
                      ),
                      Expanded(
                        child: LabeledField(
                          label: l10n.medsUnitLabel,
                          child: DropdownButtonFormField<String>(
                            initialValue: _unit,
                            items: [
                              for (final unit in medUnits)
                                DropdownMenuItem(value: unit, child: Text(medUnitLabel(l10n, unit))),
                            ],
                            onChanged: (v) => setState(() => _unit = v ?? _unit),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  LabeledField(
                    label: l10n.medsTimesLabel,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final part in medParts)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            horizontalTitleGap: 1,
                            leading: Checkbox(
                              shape: const CircleBorder(),
                              value: _slots.containsKey(part),
                              onChanged: (on) => setState(() {
                                if (on == true) {
                                  _slots[part] = _defaultTime(part);
                                } else {
                                  _slots.remove(part);
                                }
                              }),
                            ),
                            title: Text(medPartLabel(l10n, part)),
                            trailing: switch (_slots[part]) {
                              final time? => TextButton.icon(
                                onPressed: () => _pickTime(part),
                                icon: const Icon(TablerIcons.clock, size: 18),
                                label: Text(agendaTimeLabel(time.hour, time.minute)),
                              ),
                              _ => null,
                            },
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    spacing: 10,
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _pickDate(start: true),
                          icon: const Icon(TablerIcons.calendar, size: 18),
                          label: Text(agendaShortDateLabel(context, _start)),
                        ),
                      ),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _end == null ? null : () => _pickDate(start: false),
                          icon: const Icon(TablerIcons.calendar, size: 18),
                          label: Text(_end == null ? l10n.medsOngoing : agendaShortDateLabel(context, _end!)),
                        ),
                      ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(l10n.medsOngoing),
                    value: _end == null,
                    onChanged: (ongoing) => setState(() => _end = ongoing ? null : _start.add(const Duration(days: 6))),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6, left: 4),
                      child: Text(_error!, style: t.textTheme.bodySmall?.copyWith(color: scheme.error)),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Row(
              children: [
                const Spacer(),
                TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.agendaCancel)),
                const SizedBox(width: 8),
                FilledButton(onPressed: _save, child: Text(l10n.agendaSave)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
