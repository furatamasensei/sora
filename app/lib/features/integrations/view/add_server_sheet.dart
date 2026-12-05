import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/keyboard_inset.dart';
import '../../../core/widgets/labeled_field.dart';
import '../../../l10n/l10n.dart';
import '../bloc/connectors_cubit.dart';
import 'widgets/connector_tile.dart';

/// The add-server form, in an adaptive sheet: address (required) and name; a refused address shows its reason under the
/// fields. A saved server is connected right away, so the sheet only closes on success.
class AddServerSheet extends StatefulWidget {
  const AddServerSheet({super.key});

  @override
  State<AddServerSheet> createState() => _AddServerSheetState();
}

class _AddServerSheetState extends State<AddServerSheet> {
  final _url = TextEditingController();
  final _name = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _url.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    if (_busy) return;
    final url = _url.text.trim();
    if (url.isEmpty) {
      setState(() => _error = 'insecure_url');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final name = _name.text.trim();
    final cubit = context.read<ConnectorsCubit>();
    final error = await cubit.addCustom(url, name: name.isEmpty ? null : name);
    if (!mounted) return;
    // the cubit connects right after saving: a connect failure keeps the server in the list, so the form closes and the
    // address problems that keep it out (private, not MCP, ...) stay on the form
    final saved = error == null || cubit.state.items.any((c) => c.custom && c.url == url);
    if (saved) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final l10n = context.l10n;
    return KeyboardInset(
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.connectorsAddServerTitle, style: t.textTheme.titleMedium),
              const SizedBox(height: 8),
              Text(
                l10n.connectorsAddServerHelp,
                style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              LabeledField(
                label: l10n.connectorsAddServerUrl,
                child: TextField(
                  controller: _url,
                  autofocus: true,
                  enabled: !_busy,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(hintText: 'https://'),
                ),
              ),
              const SizedBox(height: 12),
              LabeledField(
                label: l10n.connectorsAddServerName,
                child: TextField(
                  controller: _name,
                  enabled: !_busy,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _add(),
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                  child: Text(
                    connectorsErrorText(l10n, _error!),
                    style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.error),
                  ),
                ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: _busy ? null : () => Navigator.of(context).pop(),
                    child: Text(l10n.integrationsCancel),
                  ),
                  FilledButton(
                    onPressed: _busy ? null : _add,
                    child: _busy
                        ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(l10n.connectorsAddServerAction),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
