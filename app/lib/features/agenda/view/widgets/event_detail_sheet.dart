import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../core/layout/adaptive_sheet.dart';
import '../../../../core/widgets/dialogs.dart';
import '../../../../l10n/l10n.dart';
import '../../bloc/agenda_cubit.dart';
import '../../data/agenda_event.dart';
import 'calendar_grid.dart';
import 'event_sheet.dart';

/// An event, read only: what, when, where and the reminder. Editing opens the form; the detail never is one.
Future<void> openEventDetail(BuildContext context, AgendaCubit cubit, AgendaEvent event) =>
    showAdaptiveSheet<void>(context, builder: (_) => _EventDetail(cubit: cubit, event: event));

class _EventDetail extends StatelessWidget {
  const _EventDetail({required this.cubit, required this.event});

  final AgendaCubit cubit;
  final AgendaEvent event;

  Future<void> _delete(BuildContext context) async {
    final l10n = context.l10n;
    final ok = await confirm(
      context,
      title: l10n.agendaDeleteTitle,
      body: l10n.agendaDeleteBody(event.title),
      action: l10n.agendaDelete,
    );
    if (!ok || !context.mounted) return;
    Navigator.pop(context);
    unawaited(cubit.deleteEvent(event.id));
  }

  void _edit(BuildContext context) {
    // the sheet closes first, so the form is never stacked on the detail
    final outer = Navigator.of(context).context;
    Navigator.pop(context);
    unawaited(openEventSheet(outer, cubit, event: event));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final l10n = context.l10n;
    final muted = scheme.onSurfaceVariant;
    final ev = event;
    final time = ev.allDay
        ? l10n.agendaAllDay
        : '${agendaTimeLabel(ev.start.hour, ev.start.minute)} – ${agendaTimeLabel(ev.end.hour, ev.end.minute)}';
    final remind = switch (ev.notifyMinutesBefore) {
      null => null,
      0 => l10n.agendaReminderAtStart,
      60 => l10n.agendaReminderHour,
      final m => l10n.agendaReminderMinutes(m),
    };

    Widget row(IconData icon, String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 14,
        children: [
          Icon(icon, size: 20, color: muted),
          Expanded(child: Text(text, style: t.textTheme.bodyLarge)),
        ],
      ),
    );

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                Container(
                  width: 6,
                  height: 32,
                  margin: const EdgeInsets.only(top: 2),
                  decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(3)),
                ),
                Expanded(
                  child: Text(ev.title, style: t.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                ),
              ],
            ),
            const SizedBox(height: 12),
            row(TablerIcons.calendar, agendaFullDateLabel(context, ev.start)),
            row(TablerIcons.clock, time),
            if (ev.location.isNotEmpty) row(TablerIcons.mapPin, ev.location),
            if (remind != null) row(TablerIcons.bell, remind),
            if (ev.desc.isNotEmpty) row(TablerIcons.notes, ev.desc),
            const SizedBox(height: 16),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () => _delete(context),
                  icon: Icon(TablerIcons.trash, size: 18, color: scheme.error),
                  label: Text(l10n.agendaDelete, style: TextStyle(color: scheme.error)),
                ),
                const Spacer(),
                FilledButton.tonalIcon(
                  onPressed: () => _edit(context),
                  icon: const Icon(TablerIcons.pencil, size: 18),
                  label: Text(l10n.agendaEdit),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
