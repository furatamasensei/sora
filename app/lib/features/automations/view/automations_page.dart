// The Otomasi page: the owner's scheduled tasks, each with its switch, next run and last result. The server runs them;
// the page only writes the words and the schedule (specs/018-automations).
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/layout/adaptive_sheet.dart';
import '../../../core/load_status.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/readable.dart';
import '../../../l10n/l10n.dart';
import '../bloc/automations_cubit.dart';
import '../data/automations_repository.dart';
import 'widgets/automation_editor_sheet.dart';
import 'widgets/automation_texts.dart';

import 'package:sora/core/widgets/edge_fade.dart';

class AutomationsPage extends StatelessWidget {
  const AutomationsPage({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (ctx) => AutomationsCubit(ctx.read<AutomationsRepository>())..load(),
    child: const _AutomationsView(),
  );
}

class _AutomationsView extends StatelessWidget {
  const _AutomationsView();

  Future<void> _open(BuildContext context, Automation? automation) async {
    final cubit = context.read<AutomationsCubit>();
    await showAdaptiveSheet<bool>(
      context,
      builder: (_) => AutomationEditorSheet(cubit: cubit, automation: automation),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final t = Theme.of(context);
    final cubit = context.read<AutomationsCubit>();
    return Scaffold(
      appBar: FadeAppBar(title: Text(l10n.automationsTitle)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _open(context, null),
        icon: const Icon(TablerIcons.plus),
        label: Text(l10n.automationsNew),
      ),
      body: BlocBuilder<AutomationsCubit, AutomationsState>(
        builder: (context, s) {
          if (s.status == LoadStatus.loading && s.items.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }
          if (s.status == LoadStatus.failed && s.items.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(TablerIcons.cloudOff, size: 56, color: t.colorScheme.outline),
                  const SizedBox(height: 16),
                  Text(l10n.automationsLoadFailed, style: t.textTheme.titleMedium, textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  TextButton(onPressed: cubit.load, child: Text(l10n.integrationsRetry)),
                ],
              ),
            );
          }
          if (s.items.isEmpty) {
            return EmptyState(
              icon: TablerIcons.calendarRepeat,
              title: l10n.automationsEmptyTitle,
              body: l10n.automationsEmptyBody,
            );
          }
          return Readable(
            child: RefreshIndicator(
              onRefresh: () => cubit.load(force: true),
              // flat rows on the page, split by a line
              child: ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                itemCount: s.items.length + 1,
                separatorBuilder: (_, i) => i == 0 ? const SizedBox.shrink() : const Divider(height: 1),
                itemBuilder: (context, i) {
                  if (i == 0) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
                      child: Text(
                        l10n.automationsIntro,
                        style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                      ),
                    );
                  }
                  final a = s.items[i - 1];
                  return _AutomationTile(automation: a, busy: s.busy == a.id, onTap: () => _open(context, a));
                },
              ),
            ),
          );
        },
      ),
    );
  }
}

/// One automation: its name, the schedule in words, the next run and the last result, with its switch and its menu.
class _AutomationTile extends StatelessWidget {
  const _AutomationTile({required this.automation, required this.busy, required this.onTap});

  final Automation automation;
  final bool busy;
  final VoidCallback onTap;

  Future<void> _toggle(BuildContext context, bool on) async {
    final r = await context.read<AutomationsCubit>().setEnabled(automation, on);
    if (!context.mounted || r.ok) return;
    toast(context, context.l10n.automationsServerError);
  }

  Future<void> _runNow(BuildContext context) async {
    final r = await context.read<AutomationsCubit>().runNow(automation.id);
    if (!context.mounted) return;
    toast(context, r.ok ? context.l10n.automationsQueued : context.l10n.automationsServerError);
  }

  Future<void> _delete(BuildContext context) async {
    final l10n = context.l10n;
    final sure = await confirm(
      context,
      title: l10n.automationsDeleteConfirm(automation.name),
      body: l10n.automationsDeleteConfirmBody,
    );
    if (!sure || !context.mounted) return;
    final r = await context.read<AutomationsCubit>().delete(automation.id);
    if (!context.mounted || r.ok) return;
    toast(context, l10n.automationsServerError);
  }

  IconData get _kindIcon => switch (automation.schedule.kind) {
    AutomationKind.daily => TablerIcons.sun,
    AutomationKind.weekly => TablerIcons.calendarWeek,
    AutomationKind.monthly => TablerIcons.calendarMonth,
  };

  /// Long-pressing a row: run it now, edit it or delete it, from a sheet.
  Future<void> _actions(BuildContext context) async {
    final l10n = context.l10n;
    final error = Theme.of(context).colorScheme.error;
    final t = Theme.of(context);
    Widget action(IconData icon, String label, String value, {bool danger = false}) => Builder(
      builder: (sheet) => ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 24),
        leading: Icon(icon, color: danger ? error : null),
        title: Text(label, style: danger ? TextStyle(color: error) : null),
        onTap: () => Navigator.pop(sheet, value),
      ),
    );
    final pick = await showAdaptiveSheet<String>(
      context,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // which automation this is about: the row's own icon, name and schedule
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundColor: t.colorScheme.secondaryContainer,
                    child: Icon(_kindIcon, size: 20, color: t.colorScheme.onSecondaryContainer),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(automation.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.titleMedium),
                        Text(
                          automationScheduleLabel(context, automation.schedule),
                          style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            const SizedBox(height: 8),
            action(TablerIcons.playerPlay, l10n.automationsRunNow, 'run'),
            action(TablerIcons.pencil, l10n.automationsEdit, 'edit'),
            action(TablerIcons.trash, l10n.automationsDelete, 'delete', danger: true),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!context.mounted) return;
    switch (pick) {
      case 'run':
        await _runNow(context);
      case 'edit':
        onTap();
      case 'delete':
        await _delete(context);
    }
  }

  Widget _switch(BuildContext context) => busy
      ? const Padding(
          padding: EdgeInsets.symmetric(horizontal: 12),
          child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)),
        )
      : Switch(value: automation.enabled, onChanged: (v) => _toggle(context, v));

  /// The last run as an icon and a colour: done, failed, skipped, or not run yet.
  (IconData, Color) _status(ThemeData t) => switch (automation.lastStatus) {
    'failed' => (TablerIcons.alertTriangle, t.colorScheme.error),
    'skipped' => (TablerIcons.playerSkipForward, t.colorScheme.onSurfaceVariant),
    null => (TablerIcons.clock, t.colorScheme.onSurfaceVariant),
    _ => (TablerIcons.circleCheck, const Color(0xFF199E70)),
  };

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final result = automationResultLabel(context, automation);
    final on = t.colorScheme.onSurfaceVariant;
    final a = automation;
    final kindIcon = _kindIcon;
    final (statusIcon, statusColor) = _status(t);
    final dim = a.enabled ? 1.0 : 0.55;
    // the schedule's kind as the icon, the last run as a coloured line; a paused one is faded
    return InkWell(
      onTap: busy ? null : onTap,
      onLongPress: busy ? null : () => _actions(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Opacity(
              opacity: dim,
              child: CircleAvatar(
                radius: 20,
                backgroundColor: t.colorScheme.secondaryContainer,
                child: Icon(kindIcon, size: 20, color: t.colorScheme.onSecondaryContainer),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Opacity(
                opacity: dim,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(a.name, style: t.textTheme.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 2),
                    Text(
                      automationScheduleLabel(context, a.schedule),
                      style: t.textTheme.bodySmall?.copyWith(color: on),
                    ),
                    if (result != null) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(statusIcon, size: 14, color: statusColor),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              result,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.textTheme.bodySmall?.copyWith(color: statusColor),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            _switch(context),
          ],
        ),
      ),
    );
  }
}

