import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/load_status.dart';
import '../../../core/widgets/readable.dart';
import '../../../l10n/l10n.dart';
import '../bloc/byok_cubit.dart';
import '../data/byok_models.dart';
import '../data/byok_repository.dart';
import 'widgets/byok_sheets.dart';
import 'package:sora/core/widgets/edge_fade.dart';

/// The owner's own provider keys and where each capability runs (specs/025-byok). Shown on every tier.
class ByokPage extends StatelessWidget {
  const ByokPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return BlocProvider(
      create: (ctx) => ByokCubit(ctx.read<ByokRepository>(), l10n: l)..load(),
      child: const _ByokView(),
    );
  }
}

class _ByokView extends StatefulWidget {
  const _ByokView();

  @override
  State<_ByokView> createState() => _ByokViewState();
}

class _ByokViewState extends State<_ByokView> {
  late final _cubit = context.read<ByokCubit>();

  /// A sheet is open: it says its own refusal, so no snackbar behind it.
  bool _sheet = false;

  @override
  void initState() {
    super.initState();
    _cubit.stream.listen((s) {
      final message = s.message;
      if (message != null && mounted && !_sheet) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      }
    });
  }

  Future<void> _sheetRun(Future<void> Function() action) async {
    _sheet = true;
    try {
      await action();
    } finally {
      _sheet = false;
    }
  }

  Future<void> _delete(ByokKey key) async {
    final l = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(l.byokDeleteTitle),
        content: Text(l.byokDeleteBody(key.name)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(l.settingsCancel)),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(l.byokDelete)),
        ],
      ),
    );
    if (ok == true) await _cubit.remove(key.provider);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final t = Theme.of(context);
    return Scaffold(
      appBar: FadeAppBar(title: Text(l.byokTitle)),
      body: BlocBuilder<ByokCubit, ByokState>(
        builder: (context, s) {
          final snapshot = s.snapshot;
          if (s.status == LoadStatus.loading && snapshot == null) {
            return const Center(child: CircularProgressIndicator());
          }
          final keys = snapshot?.keys ?? const <ByokKey>[];
          return Readable(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
              children: [
                _Group(
                  children: [
                    if (keys.isEmpty)
                      ListTile(
                        leading: const Icon(TablerIcons.key),
                        title: Text(l.byokNoKeys),
                        subtitle: Text(l.byokNoKeysWhy),
                      )
                    else
                      for (final key in keys)
                        ListTile(
                          leading: const Icon(TablerIcons.key),
                          title: Text(key.name),
                          subtitle: Text('${l.byokKeyEnds(key.last4)} · ${l.byokKeyActive}'),
                          trailing: IconButton(
                            tooltip: l.byokDelete,
                            icon: const Icon(TablerIcons.trash),
                            onPressed: s.busy ? null : () => unawaited(_delete(key)),
                          ),
                        ),
                    ListTile(
                      leading: const Icon(TablerIcons.plus),
                      title: Text(l.byokAddKey),
                      onTap: s.busy ? null : () => unawaited(_sheetRun(() => addKey(context, _cubit))),
                    ),
                  ],
                ),
                _Group(
                  children: [
                    for (final capability in ByokSnapshot.capabilities)
                      _CapabilityRow(
                        capability: capability,
                        snapshot: snapshot,
                        onTap: s.busy ? null : () => unawaited(_sheetRun(() => editRoute(context, _cubit, capability))),
                      ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    l.byokFootnote,
                    style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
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

/// One capability: the provider and model it runs on, or Sora's own path.
class _CapabilityRow extends StatelessWidget {
  const _CapabilityRow({required this.capability, required this.snapshot, required this.onTap});
  final String capability;
  final ByokSnapshot? snapshot;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final route = snapshot?.routes[capability];
    final provider = route == null ? null : snapshot?.provider(route.provider)?.name ?? route.provider;
    final title = switch (capability) {
      'chat' => l.byokCapChat,
      'stt' => l.byokCapStt,
      _ => l.byokCapTts,
    };
    final icon = switch (capability) {
      'chat' => TablerIcons.message,
      'stt' => TablerIcons.microphone,
      _ => TablerIcons.volume,
    };
    final detail = route == null
        ? l.byokUsingSora
        : [provider, if (route.model.isNotEmpty) route.model].whereType<String>().join(' · ');
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(detail),
      trailing: const Icon(TablerIcons.chevronRight),
      onTap: onTap,
    );
  }
}

/// A group of rows on one rounded surface, as Settings draws them.
class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: t.colorScheme.surfaceContainer,
            borderRadius: BorderRadius.circular(20),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (i, c) in children.indexed) ...[
                  if (i > 0) Divider(height: 1, indent: 56, color: t.dividerColor),
                  c,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
