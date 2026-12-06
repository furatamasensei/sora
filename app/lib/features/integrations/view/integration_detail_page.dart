import '../../../core/platform.dart';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/layout/adaptive_sheet.dart';
import '../../../core/layout/window_size.dart';
import '../../../core/load_status.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/readable.dart';
import '../../../l10n/errors.dart';
import '../../../l10n/l10n.dart';
import '../bloc/integrations_cubit.dart';
import '../data/integrations_repository.dart';
import 'tool_texts.dart';
import 'widgets/plugin_about.dart';
import 'widgets/sync_offer_sheet.dart';
import 'widgets/tool_tile.dart';
import 'package:sora/core/widgets/edge_fade.dart';
import 'package:url_launcher/url_launcher.dart';

/// One tool: what Sora can and never does with it, the connected Google account, and its actions.
class IntegrationDetailPage extends StatelessWidget {
  const IntegrationDetailPage({super.key, required this.toolId, this.canInstall});

  final String toolId;
  final bool? canInstall;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (ctx) => IntegrationsCubit(ctx.read<IntegrationsRepository>())..load(),
    child: _DetailView(toolId: toolId, installable: canInstall ?? isAndroid),
  );
}

/// Installs tool [id] (Google's permission screen); a refusal shows as a toast, and a new Calendar offers the sync.
/// The plugins page's Install button and the tool's page both run this.
Future<void> installTool(BuildContext context, IntegrationsCubit cubit, String id) async {
  final l10n = context.l10n;
  final r = await cubit.install(id);
  if (!context.mounted || r == null) return; // null: the owner closed Google's screen
  if (!r.ok) {
    toast(context, userError(l10n, r));
    return;
  }
  if (id == 'calendar') await _offerSync(context, cubit);
}

/// Just installed Calendar: offer the two-way sync when the agenda holds events Google never got.
Future<void> _offerSync(BuildContext context, IntegrationsCubit cubit) async {
  final count = await cubit.localOnly();
  if (!context.mounted || count <= 0) return;
  final go = await showAdaptiveSheet<bool>(
    context,
    builder: (ctx) => SyncOfferSheet(
      count: count,
      onSync: () => Navigator.pop(ctx, true),
      onLater: () => Navigator.pop(ctx, false),
    ),
  );
  if (go == true && context.mounted) await _sync(context, cubit);
}

Future<void> _sync(BuildContext context, IntegrationsCubit cubit) async {
  final l10n = context.l10n;
  final result = await cubit.syncAgenda();
  if (!context.mounted) return;
  toast(context, result == null ? l10n.integrationsSyncFailed : l10n.integrationsSyncDone(result.$1, result.$2));
}

class _DetailView extends StatelessWidget {
  const _DetailView({required this.toolId, required this.installable});
  final String toolId;
  final bool installable;

  Future<void> _install(BuildContext context) => installTool(context, context.read<IntegrationsCubit>(), toolId);

  /// Google's own picker, in the browser: the files picked there become Sora's to read and edit.
  Future<void> _pick(BuildContext context, IntegrationsCubit cubit) async {
    final l10n = context.l10n;
    final (url, r) = await cubit.pickerUrl();
    if (!context.mounted) return;
    if (url == null) return toast(context, userError(l10n, r));
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  Future<void> _remove(BuildContext context, IntegrationTool tool) async {
    final l10n = context.l10n;
    final name = l10n.toolName(tool.id);
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.integrationsRemoveTitle(name)),
        content: Text(l10n.integrationsRemoveBody(name)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.integrationsCancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l10n.integrationsRemove)),
        ],
      ),
    );
    if (go != true || !context.mounted) return;
    final r = await context.read<IntegrationsCubit>().uninstall(tool.id);
    if (!context.mounted) return;
    if (!r.ok) {
      toast(context, userError(l10n, r));
      return;
    }
    if (context.canPop()) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final t = Theme.of(context);
    final cubit = context.read<IntegrationsCubit>();
    return Scaffold(
      appBar: FadeAppBar(title: Text(l10n.toolName(toolId))),
      body: BlocBuilder<IntegrationsCubit, IntegrationsState>(
        builder: (context, s) {
          final tool = s.tool(toolId);
          if (tool == null) {
            if (s.status == LoadStatus.failed) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(l10n.integrationsLoadFailed, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    TextButton(onPressed: cubit.load, child: Text(l10n.integrationsRetry)),
                  ],
                ),
              );
            }
            if (s.status == LoadStatus.ready) return Center(child: Text(l10n.errorNotFound));
            return const Center(child: CircularProgressIndicator());
          }
          final busy = s.busy == tool.id;
          final wide = WindowSize.of(context) != WindowSize.compact;
          return Readable(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                Row(
                  spacing: 12,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ToolIcon(id: tool.id, size: 56),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(l10n.toolName(tool.id), style: t.textTheme.titleMedium),
                          const SizedBox(height: 2),
                          Text(l10n.toolDescription(tool.id), style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  spacing: 8,
                  children: [
                    Flexible(child: IntegrationStateChip(tool: tool)),
                    if (tool.installed && tool.account != null)
                      Flexible(
                        child: Text(
                          l10n.integrationsAccount(tool.account!),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                if (!tool.installed || tool.needsReconnect) _installAction(context, tool, busy),
                if (tool.installed) ...[
                  const SizedBox(height: 4),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton(
                      onPressed: busy ? null : () => _remove(context, tool),
                      child: Text(l10n.integrationsRemove),
                    ),
                  ),
                ],
                if (tool.installed && !tool.needsReconnect && const {'drive', 'docs', 'sheets', 'forms', 'slides'}.contains(tool.id))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(TablerIcons.folderOpen),
                    title: Text(l10n.integrationsPickFiles),
                    subtitle: Text(l10n.integrationsPickFilesHint),
                    trailing: const Icon(TablerIcons.externalLink, size: 18),
                    onTap: busy ? null : () => _pick(context, cubit),
                  ),
                if (tool.installed && tool.id == 'calendar')
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: busy ? null : () => _sync(context, cubit),
                      icon: const Icon(TablerIcons.refresh, size: 18),
                      label: Text(l10n.integrationsSyncNow),
                    ),
                  ),
                const Divider(height: 32),
                // wide: the two lists side by side, so a desktop window is not a long column
                if (wide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 24,
                    children: [
                      Expanded(child: _CanNever(title: l10n.integrationsCanTitle, text: l10n.toolCan(tool.id), never: false)),
                      Expanded(child: _CanNever(title: l10n.integrationsNeverTitle, text: l10n.toolNever(tool.id), never: true)),
                    ],
                  )
                else ...[
                  _CanNever(title: l10n.integrationsCanTitle, text: l10n.toolCan(tool.id), never: false),
                  const SizedBox(height: 20),
                  _CanNever(title: l10n.integrationsNeverTitle, text: l10n.toolNever(tool.id), never: true),
                ],
                // what it is for and what to ask, below the promises of what Sora can and never does
                const SizedBox(height: 24),
                PluginAbout(id: tool.id),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _installAction(BuildContext context, IntegrationTool tool, bool busy) {
    final l10n = context.l10n;
    // a computer cannot open Google's permission screen (that is the phone's Google Sign-In)
    if (!installable) {
      return Align(
        alignment: Alignment.centerLeft,
        child: Text(l10n.integrationsPhoneInstall, style: Theme.of(context).textTheme.bodyMedium),
      );
    }
    final reconnect = tool.needsReconnect;
    return Align(
      alignment: Alignment.centerLeft,
      child: FilledButton.icon(
        onPressed: busy ? null : () => _install(context),
        icon: busy
            ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
            : Icon(reconnect ? TablerIcons.refresh : TablerIcons.plus, size: 18),
        label: Text(reconnect ? l10n.integrationsReconnect : l10n.integrationsInstall),
      ),
    );
  }
}

/// One heading with one line: what Sora can do, or never does.
class _CanNever extends StatelessWidget {
  const _CanNever({required this.title, required this.text, required this.never});
  final String title;
  final String text;
  final bool never;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final color = never ? t.colorScheme.onSurfaceVariant : t.colorScheme.onSurface;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          spacing: 6,
          children: [
            Icon(never ? TablerIcons.plugX : TablerIcons.plugConnected, size: 16, color: t.colorScheme.onSurfaceVariant),
            Flexible(child: Text(title, style: t.textTheme.labelLarge?.copyWith(color: t.colorScheme.onSurfaceVariant))),
          ],
        ),
        const SizedBox(height: 6),
        Text(text, style: t.textTheme.bodyMedium?.copyWith(color: color)),
      ],
    );
  }
}
