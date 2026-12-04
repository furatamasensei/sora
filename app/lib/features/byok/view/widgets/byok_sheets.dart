import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../core/widgets/edge_fade.dart';
import '../../../../core/layout/adaptive_sheet.dart';
import '../../../../core/widgets/keyboard_inset.dart';
import '../../../../core/widgets/labeled_field.dart';
import '../../../../l10n/l10n.dart';
import '../../bloc/byok_cubit.dart';
import '../../data/byok_models.dart';

/// The add sheet: a provider, a masked key, and a save that asks the provider first.
Future<void> addKey(BuildContext context, ByokCubit cubit) =>
    showAdaptiveSheet<void>(context, builder: (_) => _AddKeySheet(cubit: cubit));

class _AddKeySheet extends StatefulWidget {
  const _AddKeySheet({required this.cubit});
  final ByokCubit cubit;

  @override
  State<_AddKeySheet> createState() => _AddKeySheetState();
}

class _AddKeySheetState extends State<_AddKeySheet> {
  final _key = TextEditingController();
  String? _provider;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final provider = _provider;
    final key = _key.text.trim();
    if (provider == null || key.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = await widget.cubit.add(provider, key);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _busy = false;
      _error = widget.cubit.state.message ?? context.l10n.byokKeyInvalid;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final t = Theme.of(context);
    final providers = widget.cubit.state.snapshot?.providers ?? const <ByokProvider>[];
    return SafeArea(
      child: KeyboardInset(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: FadedScroll(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                      child: Text(l.byokAddKey, style: t.textTheme.titleMedium),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final provider in providers)
                            ChoiceChip(
                              label: Text(provider.name),
                              selected: _provider == provider.id,
                              onSelected: _busy ? null : (_) => setState(() => _provider = provider.id),
                            ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
                      child: LabeledField(
                        label: l.byokKeyField,
                        child: TextField(
                          controller: _key,
                          obscureText: true,
                          autocorrect: false,
                          enableSuggestions: false,
                          enabled: !_busy,
                          decoration: InputDecoration(hintText: l.byokKeyFieldHint),
                          onChanged: (_) => setState(() {}),
                          onSubmitted: (_) => unawaited(_save()),
                        ),
                      ),
                    ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                        child: Text(_error!, style: TextStyle(color: t.colorScheme.error)),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                      child: Text(
                        l.byokKeyFootnote,
                        style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
              child: FilledButton(
                onPressed: _busy || _provider == null || _key.text.trim().isEmpty
                    ? null
                    : () => unawaited(_save()),
                child: Text(_busy ? l.byokSaving : l.byokSave),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The route sheet: Sora's own path, a provider, then one of its models.
Future<void> editRoute(BuildContext context, ByokCubit cubit, String capability) =>
    showAdaptiveSheet<void>(context, builder: (_) => _RouteSheet(cubit: cubit, capability: capability));

class _RouteSheet extends StatefulWidget {
  const _RouteSheet({required this.cubit, required this.capability});
  final ByokCubit cubit;
  final String capability;

  @override
  State<_RouteSheet> createState() => _RouteSheetState();
}

class _RouteSheetState extends State<_RouteSheet> {
  String? _provider;
  List<String>? _models;
  String? _error;
  bool _loading = false;
  bool _busy = false;

  Future<void> _pick(String? provider) async {
    if (provider == null) {
      setState(() => _busy = true);
      final ok = await widget.cubit.setRoute(widget.capability, null);
      if (!mounted) return;
      if (ok) {
        Navigator.of(context).pop();
      } else {
        setState(() {
          _busy = false;
          _error = widget.cubit.state.message;
        });
      }
      return;
    }
    setState(() {
      _provider = provider;
      _loading = true;
      _error = null;
    });
    final models = await widget.cubit.models(provider);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _models = models;
      if (models == null) _error = context.l10n.byokModelsFailed;
    });
  }

  Future<void> _choose(String model) async {
    final provider = _provider;
    if (provider == null) return;
    setState(() => _busy = true);
    final ok = await widget.cubit.setRoute(widget.capability, provider, model: model);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _busy = false;
        _error = widget.cubit.state.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final t = Theme.of(context);
    final snapshot = widget.cubit.state.snapshot;
    final eligible = snapshot?.forCapability(widget.capability) ?? const <ByokProvider>[];
    final route = snapshot?.routes[widget.capability];
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(_title(l, widget.capability), style: t.textTheme.titleMedium),
            ),
            if (_models == null) ...[
              if (eligible.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                  child: Text(l.byokNoProviders, textAlign: TextAlign.center),
                )
              else ...[
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                  leading: const Icon(TablerIcons.sparkles),
                  title: Text(l.byokUsingSora),
                  trailing: route == null ? Icon(TablerIcons.check, color: t.colorScheme.primary) : null,
                  selected: route == null,
                  onTap: _busy ? null : () => unawaited(_pick(null)),
                ),
                for (final provider in eligible)
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                    title: Text(provider.name),
                    subtitle: snapshot?.key(provider.id) == null
                        ? null
                        : Text(l.byokKeyEnds(snapshot!.key(provider.id)!.last4)),
                    trailing: route?.provider == provider.id
                        ? Icon(TablerIcons.check, color: t.colorScheme.primary)
                        : const Icon(TablerIcons.chevronRight),
                    selected: route?.provider == provider.id,
                    onTap: _busy ? null : () => unawaited(_pick(provider.id)),
                  ),
              ],
              if (_loading)
                const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
            ] else ...[
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                leading: const Icon(TablerIcons.chevronLeft),
                title: Text(l.byokPickModel),
                onTap: _busy
                    ? null
                    : () => setState(() {
                        _models = null;
                        _provider = null;
                      }),
              ),
              if (_models!.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                  child: Text(l.byokModelsEmpty, textAlign: TextAlign.center),
                ),
              for (final model in _models!)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                  title: Text(model),
                  trailing: route?.model == model ? Icon(TablerIcons.check, color: t.colorScheme.primary) : null,
                  selected: route?.model == model,
                  onTap: _busy ? null : () => unawaited(_choose(model)),
                ),
            ],
            if (_busy) const LinearProgressIndicator(),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                child: Text(_error!, style: TextStyle(color: t.colorScheme.error)),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  static String _title(AppLocalizations l, String capability) => switch (capability) {
    'chat' => l.byokCapChat,
    'stt' => l.byokCapStt,
    _ => l.byokCapTts,
  };
}
