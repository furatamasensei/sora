import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../core/layout/adaptive_sheet.dart';
import '../../../../core/widgets/dialogs.dart';
import '../../../../l10n/l10n.dart';
import '../../../agenda/view/widgets/calendar_grid.dart' show agendaShortDateLabel, agendaTimeLabel;
import '../../bloc/meds_cubit.dart';
import '../../data/med_days.dart';
import '../../data/medicine.dart';
import 'med_sheet.dart';

/// A medicine, read only: what it is, how much, when, and for how long. Editing opens the form; the detail never is one.
Future<void> openMedDetail(BuildContext context, MedsCubit cubit, Medicine medicine) =>
    showAdaptiveSheet<void>(context, builder: (_) => _MedDetail(cubit: cubit, medicine: medicine));

class _MedDetail extends StatelessWidget {
  const _MedDetail({required this.cubit, required this.medicine});

  final MedsCubit cubit;
  final Medicine medicine;

  Future<void> _delete(BuildContext context) async {
    final l10n = context.l10n;
    final ok = await confirm(
      context,
      title: l10n.medsDeleteTitle,
      body: l10n.medsDeleteBody(medicine.name),
      action: l10n.agendaDelete,
    );
    if (!ok || !context.mounted) return;
    Navigator.pop(context);
    unawaited(cubit.delete(medicine.id));
  }

  void _edit(BuildContext context) {
    // the sheet closes first, so the form is never stacked on the detail
    final outer = Navigator.of(context).context;
    Navigator.pop(context);
    unawaited(openMedSheet(outer, cubit, medicine: medicine));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    final l10n = context.l10n;
    final muted = scheme.onSurfaceVariant;
    final end = medicine.end;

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
                  child: Text(medicine.name, style: t.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                ),
              ],
            ),
            const SizedBox(height: 12),
            row(TablerIcons.pill, medDoseLabel(l10n, medicine.amount, medicine.unit)),
            row(
              TablerIcons.clock,
              [
                for (final slot in medicine.slots)
                  '${medPartLabel(l10n, slot.part)} ${agendaTimeLabel(slot.minutes ~/ 60, slot.minutes % 60)}',
              ].join(' · '),
            ),
            row(
              TablerIcons.calendar,
              end == null
                  ? '${agendaShortDateLabel(context, medicine.start)} – ${l10n.medsOngoing}'
                  : '${agendaShortDateLabel(context, medicine.start)} – ${agendaShortDateLabel(context, end)}',
            ),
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
                  label: Text(l10n.medsEdit),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
