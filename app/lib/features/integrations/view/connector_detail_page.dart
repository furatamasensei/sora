import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/group_card.dart';
import '../../../core/widgets/readable.dart';
import '../../../l10n/l10n.dart';
import '../../todo/view/widgets/info_chip.dart';
import '../bloc/connectors_cubit.dart';
import '../data/connectors_repository.dart';
import 'tool_texts.dart';
import 'widgets/connector_tile.dart';
import 'widgets/plugin_about.dart';

import 'package:sora/core/widgets/edge_fade.dart';

/// One other app or server: its state and account, what Sora can do with it, and connect / reconnect / disconnect.
class ConnectorDetailPage extends StatelessWidget {
  const ConnectorDetailPage({super.key, required this.id, this.source});

  final String id;

  /// The connector source; the app reads the repository above the tree (test override).
  final ConnectorsSource? source;

  @override
  Widget build(BuildContext context) {
    final src = source ?? context.read<ConnectorsRepository>();
    return BlocProvider(
      // opens with what the prefetch already knows: the list for the header, the actions below
      create: (_) => ConnectorsCubit(src, initial: src is ConnectorsRepository ? src.snapshot : null)..load(),
      child: _ConnectorDetailView(id: id, source: src),
    );
  }
}

class _ConnectorDetailView extends StatefulWidget {
  const _ConnectorDetailView({required this.id, required this.source});
  final String id;
  final ConnectorsSource source;

  @override
  State<_ConnectorDetailView> createState() => _ConnectorDetailViewState();
}

class _ConnectorDetailViewState extends State<_ConnectorDetailView> {
  late ConnectorDetail? _detail = _repo?.detailSnapshot(widget.id);
  late bool _loading = _detail == null;
  bool _failed = false;

  ConnectorsRepository? get _repo => widget.source is ConnectorsRepository ? widget.source as ConnectorsRepository : null;

  // read once, so nothing looks up an ancestor after the page is unmounted
  late final ConnectorsCubit _cubit = context.read<ConnectorsCubit>();

  // back from the browser, or after the app's access changed elsewhere: read the list and the actions again
  late final _life = AppLifecycleListener(
    onResume: () {
      if (!mounted) return;
      _cubit.resumed();
      _load();
    },
  );

  @override
  void initState() {
    super.initState();
    _life;
    _load();
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  /// The connector's actions; called again after a connection so the list is the new one.
  Future<void> _load() async {
    // nothing known yet: the disk copy first, so the page fills before the network answers
    final repo = _repo;
    if (_detail == null && repo != null) {
      try {
        final cached = await repo.detail(widget.id, cachedOnly: true);
        if (mounted) setState(() => _detail = cached);
      } catch (_) {
        // no copy on disk yet
      }
    }
    try {
      final detail = await widget.source.detail(widget.id);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _loading = false;
        _failed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = _detail == null; // a known copy stays on screen
      });
    }
  }

  Connector? _item(ConnectorsState s) {
    for (final c in s.items) {
      if (c.id == widget.id) return c;
    }
    return null;
  }

  Future<void> _connect(Connector connector) async {
    await _cubit.connect(connector.id);
    if (mounted) await _load();
  }

  Future<void> _disconnect(Connector connector) async {
    final l10n = context.l10n;
    final go = await confirm(
      context,
      title: l10n.connectorsDisconnectTitle(connector.name),
      body: l10n.connectorsDisconnectBody(connector.name),
      action: l10n.connectorsDisconnect,
      destructive: true,
    );
    if (!go || !mounted) return;
    // optimistic: its actions go at once (the cubit already shows it disconnected); a refusal reloads them
    final before = _detail;
    if (before != null) setState(() => _detail = ConnectorDetail(connector: before.connector, actions: const []));
    await _cubit.disconnect(connector.id);
    if (!mounted) return;
    if (_cubit.state.error != null) {
      setState(() => _detail = before); // the reason shows under the buttons
      return;
    }
    toast(context, l10n.connectorsDisconnected(connector.name));
    // a catalog app stays to be connected again; a custom server is gone from the list, so its page goes back
    if (_cubit.state.item(connector.id) == null) {
      if (context.canPop()) context.pop();
      return;
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final t = Theme.of(context);
    final fallback = _detail?.connector;
    return Scaffold(
      appBar: FadeAppBar(
        title: BlocBuilder<ConnectorsCubit, ConnectorsState>(
          builder: (context, s) => Text((_item(s) ?? fallback)?.name ?? ''),
        ),
      ),
      body: BlocBuilder<ConnectorsCubit, ConnectorsState>(
        builder: (context, s) {
          final connector = _item(s) ?? fallback;
          if (connector == null) {
            if (_loading) return const Center(child: CircularProgressIndicator());
            if (_failed) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(l10n.connectorsLoadFailed, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    TextButton(onPressed: _load, child: Text(l10n.integrationsRetry)),
                  ],
                ),
              );
            }
            return Center(child: Text(l10n.errorNotFound));
          }
          final busy = s.pendingId == connector.id;
          final actions = _detail?.actions ?? const <ConnectorAction>[];
          final canConnect = connector.state != ConnectorState.connected;
          final connected = connector.state != ConnectorState.available;
          return Readable(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                Row(
                  spacing: 12,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ConnectorIcon(connector: connector, size: 56),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(connector.name, style: t.textTheme.titleMedium),
                          const SizedBox(height: 2),
                          Text(
                            connectorAbout(l10n, connector.id) ?? connectorGroupName(l10n, connector.group),
                            style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  spacing: 8,
                  children: [
                    Flexible(child: ConnectorStateChip(state: connector.state)),
                    if (connector.account != null)
                      Flexible(
                        child: Text(
                          l10n.integrationsAccount(connector.account!),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                if (canConnect) ...[
                  Text(
                    l10n.connectorsConnectHint,
                    style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.icon(
                      onPressed: busy ? null : () => _connect(connector),
                      icon: busy
                          ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                          : Icon(
                              connector.state == ConnectorState.reconnect ? TablerIcons.refresh : TablerIcons.plus,
                              size: 18,
                            ),
                      label: Text(
                        connector.state == ConnectorState.reconnect ? l10n.connectorsReconnect : l10n.connectorsConnect,
                      ),
                    ),
                  ),
                ],
                if (connected) ...[
                  const SizedBox(height: 4),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton(
                      onPressed: busy ? null : () => _disconnect(connector),
                      child: Text(l10n.connectorsDisconnect),
                    ),
                  ),
                ],
                if (s.error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      connectorsErrorText(l10n, s.error!),
                      style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.error),
                    ),
                  ),
                const Divider(height: 32),
                // a catalog app explains itself above; only a custom server with no actions yet says so
                if (actions.isEmpty && l10n.pluginAbout(connector.id) == null)
                  Text(
                    l10n.connectorsActionsEmpty,
                    style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                  )
                else if (actions.isNotEmpty)
                  GroupCard(
                    label: l10n.connectorsActionsLabel,
                    children: [for (final action in actions) _ActionRow(action: action)],
                  ),
                // what it is for and what to ask: first on an app not connected yet, under its actions once it is
                PluginAbout(id: connector.id),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// One action: what it does, and whether it only reads or changes something.
class _ActionRow extends StatelessWidget {
  const _ActionRow({required this.action});
  final ConnectorAction action;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final l10n = context.l10n;
    final chip = action.readOnly
        ? InfoChip(icon: TablerIcons.eye, text: l10n.connectorsActionRead)
        : InfoChip(icon: TablerIcons.pencil, text: l10n.connectorsActionChange, color: t.colorScheme.onSurfaceVariant);
    final description = action.description;
    return ListTile(
      title: Text(action.title ?? action.name),
      subtitle: description.isEmpty
          ? null
          : Text(description, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
      trailing: FittedBox(fit: BoxFit.scaleDown, child: chip),
    );
  }
}
