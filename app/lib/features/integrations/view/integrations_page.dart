import '../../../core/platform.dart';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/layout/adaptive_sheet.dart';
import '../../../core/load_status.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/readable.dart';
import '../../../l10n/l10n.dart';
import '../bloc/connectors_cubit.dart';
import '../bloc/integrations_cubit.dart';
import '../data/connectors_repository.dart';
import '../data/integrations_repository.dart';
import '../../../core/widgets/dialogs.dart';
import 'add_server_sheet.dart';
import 'integration_detail_page.dart' show installTool;
import 'tool_texts.dart';
import 'widgets/connector_tile.dart';
import 'widgets/tool_tile.dart';

import 'package:sora/core/widgets/edge_fade.dart';

/// The Plugin page: any tool needing reconnection, every installed plugin (Google's tools and the other apps), then
/// the available Google tools as cards (two columns on a wide window), then the other apps and servers by group.
class IntegrationsPage extends StatelessWidget {
  const IntegrationsPage({super.key, this.canInstall, this.connectors});

  /// Installing needs the phone's Google Sign-In; a computer only reads the state (test override).
  final bool? canInstall;

  /// The connector source; the app reads the repository above the tree (test override).
  final ConnectorsSource? connectors;

  @override
  Widget build(BuildContext context) => MultiBlocProvider(
    providers: [
      BlocProvider(create: (ctx) => IntegrationsCubit(ctx.read<IntegrationsRepository>())..load()),
      BlocProvider(
        create: (ctx) {
          final source = connectors ?? ctx.read<ConnectorsRepository>();
          // the prefetched list draws the first frame; load() refreshes it behind
          return ConnectorsCubit(source, initial: source is ConnectorsRepository ? source.snapshot : null)..load();
        },
      ),
    ],
    child: _IntegrationsView(installable: canInstall ?? isAndroid),
  );
}

class _IntegrationsView extends StatefulWidget {
  const _IntegrationsView({required this.installable});
  final bool installable;

  @override
  State<_IntegrationsView> createState() => _IntegrationsViewState();
}

class _IntegrationsViewState extends State<_IntegrationsView> {
  // read once, so the lifecycle callback and the sheet never look up an ancestor after the page is gone
  late final ConnectorsCubit _cubit = context.read<ConnectorsCubit>();

  // back from the app's sign-in page in the browser: the connector list may have changed
  late final _life = AppLifecycleListener(onResume: _cubit.resumed);

  /// What the search field holds, lower case; '' shows everything.
  String _query = '';

  /// The app bar's filter: 'all', 'installed', 'google' (Google's tools) or a connector group.
  String _filter = 'all';

  @override
  void initState() {
    super.initState();
    _life;
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final t = Theme.of(context);
    final cubit = context.read<IntegrationsCubit>();
    final connectors = _cubit;
    return Scaffold(
      appBar: FadeAppBar(
        title: Text(l10n.integrationsTitle),
        actions: [
          PopupMenuButton<String>(
            icon: Icon(_filter == 'all' ? TablerIcons.filter : TablerIcons.filterFilled),
            initialValue: _filter,
            onSelected: (v) => setState(() => _filter = v),
            itemBuilder: (_) => [
              for (final (v, label) in [
                ('all', l10n.pluginsFilterAll),
                ('installed', l10n.integrationsStateInstalled),
                ('google', l10n.pluginsFilterGoogle),
                for (final g in ['productivity', 'creative', 'lifestyle', 'developer', 'custom'])
                  (g, connectorGroupName(l10n, g)),
              ])
                CheckedPopupMenuItem(value: v, checked: _filter == v, child: Text(label)),
            ],
          ),
        ],
      ),
      body: BlocBuilder<IntegrationsCubit, IntegrationsState>(
        builder: (context, s) {
          if (s.status == LoadStatus.loading && s.tools.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }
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
          // the search matches a plugin's name or what it does
          bool hit(String name, String? about) =>
              _query.isEmpty || name.toLowerCase().contains(_query) || (about ?? '').toLowerCase().contains(_query);
          final tools = [
            for (final x in s.tools)
              if ((_filter == 'all' || _filter == 'google' || (_filter == 'installed' && x.installed)) &&
                  hit(l10n.toolName(x.id), l10n.toolDescription(x.id)))
                x,
          ];
          final connected = [
            for (final x in tools)
              if (x.installed) x,
          ];
          final available = [
            for (final x in tools)
              if (!x.installed) x,
          ];
          Future<void> open(IntegrationTool tool) async {
            await context.push('/integrations/${tool.id}');
            // came back from the tool's page: it may have been installed or removed there
            if (context.mounted) await cubit.load();
          }

          // the button installs right here (Google's screen); a computer can't, so there it opens the page
          Widget tile(IntegrationTool tool) => ToolTile(
            tool: tool,
            onTap: () => open(tool),
            onInstall: isAndroid ? () => installTool(context, cubit, tool.id) : null,
            installing: s.busy == tool.id,
          );

          Future<void> openConnector(Connector connector) async {
            await context.push('/integrations/connectors/${connector.id}');
            // came back from the connector's page: it may have been connected or disconnected there
            if (context.mounted) await connectors.load();
          }

          return Readable(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: SearchBar(
                    hintText: l10n.pluginsSearch,
                    leading: const Icon(TablerIcons.search),
                    elevation: const WidgetStatePropertyAll(0),
                    // the card's own 16 inset, so the icon lines up with the cards' logos below
                    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 16)),
                    onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
                  ),
                ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: () async => await Future.wait([cubit.load(), connectors.load()]),
                    child: LayoutBuilder(
                      builder: (context, box) {
                        final columns = box.maxWidth >= 560 ? 2 : 1;
                        return BlocBuilder<ConnectorsCubit, ConnectorsState>(
                          builder: (context, cs) {
                            final items = [
                              for (final c in cs.items)
                                if ((_filter == 'all' ||
                                        _filter == c.group ||
                                        (_filter == 'installed' && c.state != ConnectorState.available)) &&
                                    hit(c.name, connectorAbout(l10n, c.id)))
                                  c,
                            ];
                            final rows = <Widget>[
                                for (final tool in s.tools.where((x) => x.needsReconnect))
                                  Padding(
                                    padding: const EdgeInsets.only(top: 12),
                                    child: _ReconnectBanner(tool: tool, onTap: () => open(tool)),
                                  ),
                                // what is installed first, Google's tools and the other apps together
                                if (connected.isNotEmpty || items.any((c) => c.state != ConnectorState.available))
                                  ..._section(context, l10n.integrationsStateInstalled, [
                                    for (final tool in connected) tile(tool),
                                    for (final c in items)
                                      if (c.state != ConnectorState.available)
                                        ConnectorTile(
                                          connector: c,
                                          onTap: () => openConnector(c),
                                          onInstall: () => connectNow(context, _cubit, c),
                                          installing: cs.pendingId == c.id,
                                        ),
                                  ], columns),
                                if (available.isNotEmpty)
                                  ..._section(context, l10n.integrationsSectionAvailable, [
                                    for (final tool in available) tile(tool),
                                  ], columns),
                                // unfiltered: the full catalog with its empty states and the add-server tile
                                if (_query.isEmpty && _filter == 'all')
                                  ..._connectors(context, cs, cs.items, columns, openConnector, _cubit)
                                else if (tools.isEmpty && items.isEmpty)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 32),
                                    child: Text(
                                      l10n.pluginsNoMatch,
                                      textAlign: TextAlign.center,
                                      style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                                    ),
                                  )
                                else
                                  ..._connectors(context, cs, items, columns, openConnector, _cubit, adding: false),
                            ];
                            // lazy: only the rows on screen are built and laid out (the whole list cost 15 ms of
                            // layout on open and on every letter typed in search, profiled)
                            return ListView.builder(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                              itemCount: rows.length,
                              itemBuilder: (_, i) => rows[i],
                            );
                          },
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// The other apps and servers: each catalog group's cards, then the add-server tile; loading, failed and empty states
/// follow the page.
List<Widget> _connectors(
  BuildContext context,
  ConnectorsState s,
  List<Connector> shown,
  int columns,
  void Function(Connector) open,
  ConnectorsCubit cubit, {
  bool adding = true,
}) {
  final l10n = context.l10n;
  // no "Connectors" title of its own: each group (Productivity, …) titles its cards
  final widgets = <Widget>[];
  if (s.loading && s.items.isEmpty) {
    widgets.add(
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(child: CircularProgressIndicator()),
      ),
    );
    return widgets;
  }
  if (s.items.isEmpty) {
    if (s.error != null) {
      widgets.addAll([
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              l10n.connectorsLoadFailed,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
        ),
        Center(
          child: TextButton(
            onPressed: () => context.read<ConnectorsCubit>().load(),
            child: Text(l10n.integrationsRetry),
          ),
        ),
      ]);
    } else {
      widgets.add(
        EmptyState(icon: TablerIcons.plugX, title: l10n.connectorsEmptyTitle, body: l10n.connectorsEmptyBody),
      );
    }
    widgets.add(_addServerTile(context, cubit));
    return widgets;
  }
  const order = ['productivity', 'creative', 'lifestyle', 'developer', 'custom'];
  for (final group in order) {
    // an installed one is already listed at the top
    final items = [
      for (final c in shown)
        if (c.group == group && c.state == ConnectorState.available) c,
    ];
    if (items.isEmpty) continue;
    widgets.addAll(
      _section(context, connectorGroupName(l10n, group), [
        for (final c in items) ConnectorTile(
          connector: c,
          onTap: () => open(c),
          onInstall: () => connectNow(context, cubit, c),
          installing: s.pendingId == c.id,
        ),
      ], columns),
    );
  }
  // a group the app does not know still shows, never dropped
  final rest = [
    for (final c in shown)
      if (!order.contains(c.group) && c.state == ConnectorState.available) c,
  ];
  if (rest.isNotEmpty) {
    widgets.addAll(
      _section(context, l10n.connectorsSection, [
        for (final c in rest) ConnectorTile(
          connector: c,
          onTap: () => open(c),
          onInstall: () => connectNow(context, cubit, c),
          installing: s.pendingId == c.id,
        ),
      ], columns),
    );
  }
  // a search shows only its matches
  if (adding) widgets.add(_addServerTile(context, cubit));
  return widgets;
}

/// The full-width tile that opens the add-server sheet (which needs the page's cubit: a sheet route is not under it).
Widget _addServerTile(BuildContext context, ConnectorsCubit cubit) => AddConnectorTile(
  onTap: () => showAdaptiveSheet<void>(
    context,
    builder: (_) => BlocProvider.value(value: cubit, child: const AddServerSheet()),
  ),
);

/// A section's small label above its cards.
Widget _sectionTitle(BuildContext context, String title) {
  final t = Theme.of(context);
  return Padding(
    padding: const EdgeInsets.fromLTRB(4, 24, 4, 8),
    child: Text(title, style: t.textTheme.labelLarge?.copyWith(color: t.colorScheme.primary)),
  );
}

/// A titled group of cards, [columns] to a row (two on a wide window).
List<Widget> _section(BuildContext context, String title, List<Widget> tiles, int columns) {
  return [
    _sectionTitle(context, title),
    for (var i = 0; i < tiles.length; i += columns)
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        // the cards of one row share its height; one column needs no intrinsic pass (it cost layout on every open)
        child: columns == 1 ? tiles[i] : IntrinsicHeight(
          child: Row(
            spacing: 12,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var j = i; j < i + columns; j++) Expanded(child: j < tiles.length ? tiles[j] : const SizedBox()),
            ],
          ),
        ),
      ),
  ];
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

/// The card's Install: connects at once (the app's sign-in in the browser); a refusal shows as a toast.
Future<void> connectNow(BuildContext context, ConnectorsCubit cubit, Connector c) async {
  final code = await cubit.connect(c.id);
  if (code != null && context.mounted) toast(context, connectorsErrorText(context.l10n, code));
}
