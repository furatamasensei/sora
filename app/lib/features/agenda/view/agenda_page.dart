import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/load_status.dart';
import '../../../core/widgets/keyboard_inset.dart';
import '../../../l10n/l10n.dart';
import '../../calendar/data/calendar_repository.dart';
import '../../meds/data/meds_repository.dart';
import '../../todo/data/todo_repository.dart';
import '../bloc/agenda_cubit.dart';
import '../data/agenda_event.dart';
import '../data/agenda_repository.dart';
import 'widgets/agenda_entry_tile.dart';
import 'widgets/calendar_grid.dart';
import 'widgets/day_planner.dart';
import 'widgets/event_detail_sheet.dart';
import 'widgets/event_sheet.dart';

/// A one-shot note from the cubit, in the user's language.
String agendaMessageText(BuildContext context, AgendaMessage message) {
  final l10n = context.l10n;
  return switch (message) {
    AgendaMessage.saved => l10n.agendaSaved,
    AgendaMessage.deleted => l10n.agendaDeleted,
    AgendaMessage.synced => l10n.agendaSynced,
    AgendaMessage.saveFailed => l10n.agendaSaveFailed,
    AgendaMessage.deleteFailed => l10n.agendaDeleteFailed,
    AgendaMessage.notConnected => l10n.agendaNotConnected,
    AgendaMessage.connected => l10n.agendaConnected,
    AgendaMessage.syncFailed => l10n.agendaSyncFailed,
    AgendaMessage.connectFailed => l10n.agendaConnectFailed,
  };
}

/// Unified built-in schedule screen: a one-week strip and the chosen day's events + dated to-dos.
class AgendaPage extends StatefulWidget {
  const AgendaPage({super.key, this.clock, this.initialDate});

  final DateTime Function()? clock;

  /// The day to open on, from a search result or a reminder; today when null.
  final DateTime? initialDate;

  @override
  State<AgendaPage> createState() => _AgendaPageState();
}

class _AgendaPageState extends State<AgendaPage> {
  late final AgendaCubit _cubit = AgendaCubit(
    agenda: context.read<AgendaRepository>(),
    todo: context.read<TodoRepository>(),
    calendar: context.read<CalendarRepository>(),
    meds: context.read<MedsRepository>(),
    clock: widget.clock,
    initialDate: widget.initialDate,
  )..load();

  @override
  void didUpdateWidget(covariant AgendaPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.initialDate;
    if (next != null && next != oldWidget.initialDate) {
      _cubit.selectDate(next);
    }
  }

  @override
  void dispose() {
    _cubit.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BlocProvider.value(
    value: _cubit,
    child: _AgendaView(clock: widget.clock ?? DateTime.now),
  );
}

class _AgendaView extends StatelessWidget {
  const _AgendaView({required this.clock});

  final DateTime Function() clock;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cubit = context.read<AgendaCubit>();

    return BlocConsumer<AgendaCubit, AgendaState>(
      listenWhen: (a, b) => b.messageId != a.messageId && b.message != null,
      listener: (context, s) => ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(agendaMessageText(context, s.message!)))),
      builder: (context, s) => IgnoreKeyboard(
        child: DayPlanner(
          title: l10n.agendaTitle,
          clock: clock,
          focusedDate: s.focusedDate,
          selectedDate: s.selectedDate,
          onSelectDate: cubit.selectDate,
          onChangeFocused: cubit.changeFocused,
          onToday: cubit.jumpToday,
          dayHeader: agendaFullDateLabel,
          emptyTitle: l10n.agendaEmptyTitle,
          emptyBody: l10n.agendaEmptyBody,
          loading: s.status == LoadStatus.loading && s.events.isEmpty && s.todos.isEmpty,
          busyOn: s.busyOn,
          onRefresh: () => cubit.load(force: true),
          aboveGrid: s.connected ? null : const _IntegrationsLink(),
          fab: FloatingActionButton(
            tooltip: l10n.agendaAdd,
            onPressed: () => openEventSheet(context, cubit, initialDate: s.selectedDate),
            child: const Icon(TablerIcons.plus),
          ),
          actions: [
            // syncing only exists once Calendar is installed (Integrasi); no nudge anywhere else
            if (s.connected)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 4, end: 12),
                child: Tooltip(
                  message: l10n.agendaSyncTooltip,
                  // a pill with only its word; it greys out while a sync runs
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(shape: const StadiumBorder()),
                    onPressed: s.syncing ? null : cubit.syncNow,
                    child: Text(l10n.agendaSync),
                  ),
                ),
              ),
          ],
          builder: (context, day) {
            final all = s.entriesFor(day);
            // a subtask already hangs under its dated parent's card: not a second row of its own
            bool under(AgendaDisplayItem e) =>
                e.isTodo &&
                e.path!.length > 1 &&
                all.any((p) => p.isTodo && p.listName == e.listName && p.path!.length == 1 && p.path!.first == e.path!.first);
            final entries = [for (final e in all) if (!under(e)) e];
            return agendaRows(
              context,
              entries,
              toggle: cubit.toggleTodo,
              openEvent: (e) => openEventDetail(context, cubit, e),
              toggleEvent: (e) => cubit.toggleEvent(e.id),
            );
          },
        ),
      ),
    );
  }
}

/// Where the connect banner used to be: a quiet way to the Integrasi page, never a request to connect Google.
class _IntegrationsLink extends StatelessWidget {
  const _IntegrationsLink();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          style: TextButton.styleFrom(
            foregroundColor: t.colorScheme.onSurfaceVariant,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            minimumSize: const Size(0, 32),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: () => context.push('/integrations'),
          child: Text(context.l10n.integrationsTitle, style: t.textTheme.labelMedium),
        ),
      ),
    );
  }
}
