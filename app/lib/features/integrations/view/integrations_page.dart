import '../../../core/platform.dart';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/load_status.dart';
import '../../../core/widgets/readable.dart';
import '../../../l10n/l10n.dart';
import '../bloc/integrations_cubit.dart';
import '../data/integrations_repository.dart';
import 'tool_texts.dart';
import 'widgets/tool_tile.dart';
import 'package:sora/core/widgets/edge_fade.dart';

/// The Integrasi page: a summary of what is connected, any tool needing reconnection, then the connected and the
/// available Google tools as cards (two columns on a wide window).
class IntegrationsPage extends StatelessWidget {
  const IntegrationsPage({super.key, this.canInstall});

  /// Installing needs the phone's Google Sign-In; a computer only reads the state (test override).
  final bool? canInstall;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (ctx) => IntegrationsCubit(ctx.read<IntegrationsRepository>())..load(),
    child: _IntegrationsView(installable: canInstall ?? isAndroid),
  );
}

class _IntegrationsView extends StatelessWidget {
  const _IntegrationsView({required this.installable});
  final bool installable;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final t = Theme.of(context);
    final cubit = context.read<IntegrationsCubit>();
    return Scaffold(
      appBar: FadeAppBar(title: Text(l10n.integrationsTitle)),
      body: BlocBuilder<IntegrationsCubit, IntegrationsState>(
        builder: (context, s) {
          if (s.status == LoadStatus.loading && s.tools.isEmpty) return const Center(child: CircularProgressIndicator());
          if (s.status == LoadStatus.failed && s.tools.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(TablerIcons.cloudOff, size: 56, color: t.colorScheme.outline),
                  const SizedBox(height: 16),
                  Text(l10n.integrationsLoadFailed, style: t.textTheme.titleMedium, textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  TextButton(onPressed: cubit.load, child: Text(l10n.integrationsRetry)),
                ],
              ),
            );
          }
          final connected = [for (final x in s.tools) if (x.installed) x];
          final available = [for (final x in s.tools) if (!x.installed) x];
          Future<void> open(IntegrationTool tool) async {
            await context.push('/integrations/${tool.id}');
            // came back from the tool's page: it may have been installed or removed there
            if (context.mounted) await cubit.load();
          }

          return Readable(
            child: RefreshIndicator(
              onRefresh: cubit.load,
              child: LayoutBuilder(
                builder: (context, box) {
                  final columns = box.maxWidth >= 560 ? 2 : 1;
                  return ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    children: [
                      _Summary(tools: s.tools),
                      for (final tool in s.tools.where((x) => x.needsReconnect))
                        Padding(padding: const EdgeInsets.only(top: 12), child: _ReconnectBanner(tool: tool, onTap: () => open(tool))),
                      if (connected.isNotEmpty) ..._section(context, l10n.integrationsSectionConnected, connected, columns, open),
                      if (available.isNotEmpty) ..._section(context, l10n.integrationsSectionAvailable, available, columns, open),
                    ],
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

/// A titled group of tool cards, [columns] to a row (two on a wide window).
List<Widget> _section(
  BuildContext context,
  String title,
  List<IntegrationTool> tools,
  int columns,
  void Function(IntegrationTool) open,
) {
  final t = Theme.of(context);
  return [
    Padding(
      padding: const EdgeInsets.fromLTRB(4, 24, 4, 8),
      child: Text(title, style: t.textTheme.labelLarge?.copyWith(color: t.colorScheme.primary)),
    ),
    for (var i = 0; i < tools.length; i += columns)
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        // the cards of one row share its height
        child: IntrinsicHeight(
          child: Row(
            spacing: 12,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var j = i; j < i + columns; j++)
                Expanded(child: j < tools.length ? ToolTile(tool: tools[j], onTap: () => open(tools[j])) : const SizedBox()),
            ],
          ),
        ),
      ),
  ];
}

/// How many tools are connected, their icons in a row (the unconnected ones faded), and the permission promise.
class _Summary extends StatelessWidget {
  const _Summary({required this.tools});
  final List<IntegrationTool> tools;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final l10n = context.l10n;
    final on = t.colorScheme.onPrimaryContainer;
    const icon = 36.0, step = 26.0;
    return Material(
      color: t.colorScheme.primaryContainer,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: icon,
              width: icon + step * (tools.length - 1).clamp(0, 99),
              child: Stack(
                children: [
                  for (final (i, tool) in tools.indexed)
                    Positioned(
                      left: step * i,
                      child: Opacity(
                        opacity: tool.installed ? 1 : 0.45,
                        child: DecoratedBox(
                          // a ring of the card's colour keeps overlapping icons apart
                          decoration: BoxDecoration(
                            color: t.colorScheme.surface,
                            borderRadius: BorderRadius.circular(icon * 0.3 + 2),
                            border: Border.all(color: t.colorScheme.primaryContainer, width: 2),
                          ),
                          child: ToolIcon(id: tool.id, size: icon - 4),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text(
              l10n.integrationsSummary(tools.where((x) => x.installed).length, tools.length),
              style: t.textTheme.titleMedium?.copyWith(color: on),
            ),
            const SizedBox(height: 4),
            Text(l10n.integrationsSummaryBody, style: t.textTheme.bodySmall?.copyWith(color: on)),
          ],
        ),
      ),
    );
  }
}

/// A tool whose Google grant stopped working: said at the top, a tap opens it to reconnect.
class _ReconnectBanner extends StatelessWidget {
  const _ReconnectBanner({required this.tool, required this.onTap});
  final IntegrationTool tool;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final on = t.colorScheme.onErrorContainer;
    return Material(
      color: t.colorScheme.errorContainer,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Row(
            spacing: 12,
            children: [
              Icon(TablerIcons.alertTriangle, size: 20, color: on),
              Expanded(
                child: Text(
                  context.l10n.integrationsReconnectBanner(context.l10n.toolName(tool.id)),
                  style: t.textTheme.bodyMedium?.copyWith(color: on),
                ),
              ),
              Icon(TablerIcons.chevronRight, size: 18, color: on),
            ],
          ),
        ),
      ),
    );
  }
}
