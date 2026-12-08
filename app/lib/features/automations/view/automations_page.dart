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
              child: ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                itemCount: s.items.length + 1,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (context, i) {
                  if (i == 0) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
                      child: Text(
                        l10n.automationsIntro,
                        style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                      ),
                    );
                  }
                  final a = s.items[i - 1];
                  return _AutomationTile(
                    automation: a,
                    busy: s.busy == a.id,
                    onTap: () => _open(context, a),
                  );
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

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final l10n = context.l10n;
    final result = automationResultLabel(context, automation);
    final on = t.colorScheme.onSurfaceVariant;
    return Material(
      color: t.colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: busy ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 4, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(automation.name, style: t.textTheme.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis)),
                  if (busy)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12),
                      child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                    )
                  else
                    Switch(value: automation.enabled, onChanged: (v) => _toggle(context, v)),
                  PopupMenuButton<String>(
                    tooltip: '',
                    onSelected: (v) {
                      switch (v) {
                        case 'run':
                          _runNow(context);
                        case 'delete':
                          _delete(context);
                        default:
                          onTap();
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(value: 'run', child: Text(l10n.automationsRunNow)),
                      PopupMenuItem(value: 'edit', child: Text(l10n.automationsEdit)),
                      PopupMenuItem(value: 'delete', child: Text(l10n.automationsDelete)),
                    ],
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(automationScheduleLabel(context, automation.schedule), style: t.textTheme.bodyMedium),
                    const SizedBox(height: 2),
                    Text(
                      automation.enabled && automation.nextRun > 0
                          ? l10n.automationsNextRun(automationWhenLabel(context, automation.nextRun))
                          : l10n.automationsPaused,
                      style: t.textTheme.bodySmall?.copyWith(color: on),
                    ),
                    if (result != null) ...[
                      const SizedBox(height: 8),
                      Text(result, style: t.textTheme.bodySmall?.copyWith(color: on), maxLines: 3, overflow: TextOverflow.ellipsis),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
