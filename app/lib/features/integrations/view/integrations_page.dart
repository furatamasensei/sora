import 'dart:io';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/load_status.dart';
import '../../../core/widgets/readable.dart';
import '../../../l10n/l10n.dart';
import '../bloc/integrations_cubit.dart';
import '../data/integrations_repository.dart';
import 'widgets/tool_tile.dart';

/// The Integrasi page: the five Google tools, each with what Sora can do with it and whether it is installed.
class IntegrationsPage extends StatelessWidget {
  const IntegrationsPage({super.key, this.canInstall});

  /// Installing needs the phone's Google Sign-In; a computer only reads the state (test override).
  final bool? canInstall;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (ctx) => IntegrationsCubit(ctx.read<IntegrationsRepository>())..load(),
    child: _IntegrationsView(installable: canInstall ?? Platform.isAndroid),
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
      appBar: AppBar(title: Text(l10n.integrationsTitle)),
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
          return Readable(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
              itemCount: s.tools.length,
              itemBuilder: (context, i) {
                final tool = s.tools[i];
                return ToolTile(
                  tool: tool,
                  onTap: () async {
                    await context.push('/integrations/${tool.id}');
                    // came back from the tool's page: it may have been installed or removed there
                    if (context.mounted) await cubit.load();
                  },
                );
              },
            ),
          );
        },
      ),
    );
  }
}
