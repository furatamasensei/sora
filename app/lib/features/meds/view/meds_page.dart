import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/layout/adaptive_sheet.dart';
import '../../../core/load_status.dart';
import '../../../core/widgets/group_card.dart';
import '../../../core/widgets/keyboard_inset.dart';
import '../../../l10n/l10n.dart';
import '../../agenda/view/widgets/agenda_entry_tile.dart' show treeRows;
import '../../agenda/view/widgets/calendar_grid.dart' show agendaFullDateLabel;
import '../../agenda/view/widgets/day_planner.dart';
import '../../assistant/bloc/engine_cubit.dart';
import '../../reminders/reminder_permission.dart';
import '../bloc/meds_cubit.dart';
import '../data/meds_repository.dart';
import 'widgets/dose_tile.dart';
import 'widgets/med_detail_sheet.dart';
import 'widgets/med_sheet.dart';

/// A one-shot note from the cubit, in the owner's language.
String medsMessageText(BuildContext context, MedsMessage message) {
  final l10n = context.l10n;
  return switch (message) {
    MedsMessage.saved => l10n.medsSaved,
    MedsMessage.deleted => l10n.medsDeleted,
    MedsMessage.saveFailed => l10n.medsSaveFailed,
    MedsMessage.deleteFailed => l10n.medsDeleteFailed,
  };
}

/// The Obat page: the Agenda's week strip and day pager, with the chosen day's doses in place of the day's events.
/// The strip shows a green check for a day whose doses are all taken and a red mark for a past day left with one open.
class MedsPage extends StatefulWidget {
  const MedsPage({super.key, this.clock, this.initialDate});

  final DateTime Function()? clock;

  /// The day to open on; today when null.
  final DateTime? initialDate;

  @override
  State<MedsPage> createState() => _MedsPageState();
}

class _MedsPageState extends State<MedsPage> {
  late final _cubit = MedsCubit(
    meds: context.read<MedsRepository>(),
    clock: widget.clock,
    initialDate: widget.initialDate,
  )..load();

  @override
  void didUpdateWidget(covariant MedsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.initialDate;
    if (next != null && next != oldWidget.initialDate) _cubit.selectDate(next);
  }

  @override
  void dispose() {
    _cubit.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BlocProvider.value(
    value: _cubit,
    child: BlocConsumer<MedsCubit, MedsState>(
      listenWhen: (a, b) => b.messageId != a.messageId && b.message != null,
      listener: (context, s) => ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(medsMessageText(context, s.message!)))),
      builder: (context, s) {
        final today = (widget.clock ?? DateTime.now)();
        final cubit = context.read<MedsCubit>();
        return IgnoreKeyboard(
          child: DayPlanner(
            title: context.l10n.medsTitle,
            clock: widget.clock ?? DateTime.now,
            focusedDate: s.focusedDate,
            selectedDate: s.selectedDate,
            onSelectDate: cubit.selectDate,
            onChangeFocused: cubit.changeFocused,
            onToday: cubit.jumpToday,
            dayHeader: agendaFullDateLabel,
            emptyTitle: context.l10n.medsEmptyTitle,
            emptyBody: context.l10n.medsEmptyBody,
            loading: s.status == LoadStatus.loading && s.meds.isEmpty,
            busyOn: (day) => s.dosesFor(day).isNotEmpty,
            markOn: (day) => s.markOn(day, today),
            onRefresh: () => cubit.load(force: true),
            fab: FloatingActionButton(
              tooltip: context.l10n.medsAdd,
              onPressed: () => openMedSheet(context, cubit, day: s.selectedDate),
              child: const Icon(TablerIcons.plus),
            ),
            actions: [
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 4, end: 12),
                child: IconButton(
                  tooltip: context.l10n.medsSettingsTitle,
                  icon: const Icon(TablerIcons.settings, size: 24),
                  onPressed: () => openMedsSettings(context, cubit),
                ),
              ),
            ],
            builder: (context, day) => treeRows([
              for (final dose in s.dosesFor(day))
                DoseTile(
                  dose: dose,
                  onToggle: () => cubit.toggleTaken(dose),
                  onOpen: () => openMedDetail(context, cubit, dose.medicine),
                ),
            ]),
          ),
        );
      },
    ),
  );
}

/// The two settings the owner chooses: the phone's dose reminders, and whether they also go to Google Calendar.
Future<void> openMedsSettings(BuildContext context, MedsCubit cubit) => showAdaptiveSheet<void>(
  context,
  builder: (_) => BlocProvider.value(value: cubit, child: const _MedsSettings()),
);

class _MedsSettings extends StatelessWidget {
  const _MedsSettings();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final l10n = context.l10n;
    final cubit = context.read<MedsCubit>();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.medsSettingsTitle, style: t.textTheme.titleLarge),
            const SizedBox(height: 16),
            BlocBuilder<MedsCubit, MedsState>(
              builder: (context, s) => GroupCard(
                children: [
                  SwitchListTile(
                    title: Text(l10n.medsRemind),
                    value: s.prefs.remind,
                    onChanged: (on) {
                      // a reminder only rings with the phone's notification permission
                      if (on) {
                        askReminderNotification(context.read<EngineCubit>().engine, ScaffoldMessenger.of(context), l10n);
                      }
                      cubit.setRemind(on);
                    },
                  ),
                  SwitchListTile(
                    title: Text(l10n.medsGcal),
                    subtitle: Text(l10n.medsGcalBody),
                    value: s.prefs.gcal,
                    onChanged: (on) => cubit.setGcal(on),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
