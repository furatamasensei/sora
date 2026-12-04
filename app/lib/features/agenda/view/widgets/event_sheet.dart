import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../assistant/bloc/engine_cubit.dart';
import '../../../reminders/reminder_permission.dart';
import '../../../../core/widgets/edge_fade.dart';
import '../../../../core/layout/adaptive_sheet.dart';
import '../../../../core/widgets/dialogs.dart';
import '../../../../core/widgets/keyboard_inset.dart';
import '../../../../core/widgets/labeled_field.dart';
import '../../../../l10n/l10n.dart';
import '../../bloc/agenda_cubit.dart';
import '../../data/agenda_event.dart';
import 'calendar_grid.dart';

/// Opens a bottom sheet (a dialog on a computer) to create or edit an [AgendaEvent].
Future<void> openEventSheet(
  BuildContext context,
  AgendaCubit cubit, {
  AgendaEvent? event,
  DateTime? initialDate,
}) {
  final sheet = _EventSheet(cubit: cubit, event: event, initialDate: initialDate);
  return showAdaptiveSheet<void>(context, builder: (_) => sheet);
}

class _EventSheet extends StatefulWidget {
  const _EventSheet({required this.cubit, this.event, this.initialDate});

  final AgendaCubit cubit;
  final AgendaEvent? event;
  final DateTime? initialDate;

  @override
  State<_EventSheet> createState() => _EventSheetState();
}

class _EventSheetState extends State<_EventSheet> {
  late final TextEditingController _title = TextEditingController(text: widget.event?.title ?? '');
  late final TextEditingController _location = TextEditingController(text: widget.event?.location ?? '');
  late final TextEditingController _desc = TextEditingController(text: widget.event?.desc ?? '');

  late bool _allDay = widget.event?.allDay ?? false;
  late DateTime _date = _initDate();
  late TimeOfDay _startTime = _initStartTime();
  late TimeOfDay _endTime = _initEndTime();
  late int? _notifyMinutesBefore = widget.event?.notifyMinutesBefore;

  String? _titleError;
  String? _timeError;

  DateTime _initDate() {
    final base = widget.event?.start ?? widget.initialDate ?? DateTime.now();
    return DateTime(base.year, base.month, base.day);
  }

  TimeOfDay _initStartTime() {
    final ev = widget.event;
    if (ev != null && !ev.allDay) {
      return TimeOfDay(hour: ev.start.hour, minute: ev.start.minute);
    }
    return const TimeOfDay(hour: 9, minute: 0);
  }

  TimeOfDay _initEndTime() {
    final ev = widget.event;
    if (ev != null && !ev.allDay) {
      return TimeOfDay(hour: ev.end.hour, minute: ev.end.minute);
    }
    return const TimeOfDay(hour: 10, minute: 0);
  }

  @override
  void dispose() {
    _title.dispose();
    _location.dispose();
    _desc.dispose();
    super.dispose();
  }

  int _toMinutes(TimeOfDay t) => t.hour * 60 + t.minute;

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() => _date = DateTime(picked.year, picked.month, picked.day));
    }
  }

  Future<void> _pickStartTime() async {
    final picked = await showTimePicker(context: context, initialTime: _startTime);
    if (picked == null || !mounted) return;
    setState(() {
      _startTime = picked;
      _timeError = null;
      if (_toMinutes(_endTime) <= _toMinutes(picked)) {
        final nextMin = (_toMinutes(picked) + 60).clamp(0, 23 * 60 + 59);
        _endTime = TimeOfDay(hour: nextMin ~/ 60, minute: nextMin % 60);
      }
    });
  }

  Future<void> _pickEndTime() async {
    final picked = await showTimePicker(context: context, initialTime: _endTime);
    if (picked == null || !mounted) return;
    setState(() {
      _endTime = picked;
      _timeError = _toMinutes(picked) <= _toMinutes(_startTime) ? context.l10n.agendaEndAfterStart : null;
    });
  }

  void _save() {
    final trimmedTitle = _title.text.trim();
    if (trimmedTitle.isEmpty) {
      setState(() => _titleError = context.l10n.agendaTitleRequired);
      return;
    }
    if (!_allDay && _toMinutes(_endTime) <= _toMinutes(_startTime)) {
      setState(() => _timeError = context.l10n.agendaEndAfterStart);
      return;
    }

    final DateTime start;
    final DateTime end;
    if (_allDay) {
      start = DateTime(_date.year, _date.month, _date.day);
      end = DateTime(_date.year, _date.month, _date.day + 1);
    } else {
      start = DateTime(_date.year, _date.month, _date.day, _startTime.hour, _startTime.minute);
      end = DateTime(_date.year, _date.month, _date.day, _endTime.hour, _endTime.minute);
    }

    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    // only an event with a reminder needs the engine (notifications)
    final engine = _notifyMinutesBefore == null ? null : context.read<EngineCubit>().engine;
    Navigator.pop(context);
    if (engine != null) askReminderNotification(engine, messenger, l10n);
    unawaited(
      widget.cubit.saveEvent(
        id: widget.event?.id,
        title: trimmedTitle,
        start: start,
        end: end,
        allDay: _allDay,
        location: _location.text.trim(),
        desc: _desc.text.trim(),
        notifyMinutesBefore: _notifyMinutesBefore,
      ),
    );
  }

  Future<void> _delete() async {
    final ev = widget.event;
    if (ev == null) return;
    final l10n = context.l10n;
    final ok = await confirm(
      context,
      title: l10n.agendaDeleteTitle,
      body: l10n.agendaDeleteBody(ev.title),
      action: l10n.agendaDelete,
    );
    if (!ok || !mounted) return;
    Navigator.pop(context);
    unawaited(widget.cubit.deleteEvent(ev.id));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final l10n = context.l10n;
    final isEditing = widget.event != null;

    final reminders = <(int?, String)>[
      (null, l10n.agendaReminderNone),
      (0, l10n.agendaReminderAtStart),
      (10, l10n.agendaReminderMinutes(10)),
      (15, l10n.agendaReminderMinutes(15)),
      (30, l10n.agendaReminderMinutes(30)),
      (60, l10n.agendaReminderHour),
    ];

    final items = <DropdownMenuItem<int?>>[
      for (final (value, label) in reminders) DropdownMenuItem<int?>(value: value, child: Text(label)),
      if (_notifyMinutesBefore != null && !reminders.any((o) => o.$1 == _notifyMinutesBefore))
        DropdownMenuItem<int?>(
          value: _notifyMinutesBefore,
          child: Text(l10n.agendaReminderMinutes(_notifyMinutesBefore!)),
        ),
    ];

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
                  Text(isEditing ? l10n.agendaEdit : l10n.agendaNew, style: t.textTheme.titleLarge),
                  const SizedBox(height: 16),
                  LabeledField(
                    label: l10n.agendaTitleLabel,
                    child: TextField(
                      controller: _title,
                      autofocus: !isEditing,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(hintText: l10n.agendaTitleHint, errorText: _titleError),
                      onChanged: (_) {
                        if (_titleError != null) setState(() => _titleError = null);
                      },
                    ),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(l10n.agendaAllDay),
                    value: _allDay,
                    onChanged: (v) => setState(() {
                      _allDay = v;
                      _timeError = null;
                    }),
                  ),
                  const SizedBox(height: 4),
                  OutlinedButton.icon(
                    onPressed: _pickDate,
                    icon: const Icon(TablerIcons.calendar, size: 18),
                    label: Text(l10n.agendaDateLabel(agendaShortDateLabel(context, _date))),
                    style: OutlinedButton.styleFrom(alignment: Alignment.centerLeft),
                  ),
                  if (!_allDay) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _pickStartTime,
                            icon: const Icon(TablerIcons.clock, size: 18),
                            label: Text(l10n.agendaStartLabel(agendaTimeLabel(_startTime.hour, _startTime.minute))),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _pickEndTime,
                            icon: const Icon(TablerIcons.clock, size: 18),
                            label: Text(l10n.agendaEndLabel(agendaTimeLabel(_endTime.hour, _endTime.minute))),
                          ),
                        ),
                      ],
                    ),
                    if (_timeError != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6, left: 4),
                        child: Text(_timeError!, style: t.textTheme.bodySmall?.copyWith(color: scheme.error)),
                      ),
                  ],
                  const SizedBox(height: 12),
                  LabeledField(
                    label: l10n.agendaLocationLabel,
                    child: TextField(
                      controller: _location,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(prefixIcon: Icon(TablerIcons.mapPin, size: 18)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  LabeledField(
                    label: l10n.agendaDescLabel,
                    child: TextField(controller: _desc, minLines: 1, maxLines: 3),
                  ),
                  const SizedBox(height: 12),
                  LabeledField(
                    label: l10n.agendaReminder,
                    child: DropdownButtonFormField<int?>(
                      initialValue: _notifyMinutesBefore,
                      decoration: const InputDecoration(prefixIcon: Icon(TablerIcons.bell, size: 18)),
                      items: items,
                      onChanged: (v) => setState(() => _notifyMinutesBefore = v),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Row(
              children: [
                if (isEditing) ...[
                  TextButton.icon(
                    onPressed: _delete,
                    icon: Icon(TablerIcons.trash, size: 18, color: scheme.error),
                    label: Text(l10n.agendaDelete, style: TextStyle(color: scheme.error)),
                  ),
                  const Spacer(),
                ] else
                  const Spacer(),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(l10n.agendaCancel),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _save,
                  child: Text(l10n.agendaSave),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
