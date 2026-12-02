import 'package:material_ui/material_ui.dart';

import '../../../../l10n/l10n.dart';

/// The two-way agenda sync offer, shown in an adaptive sheet right after Calendar is installed.
class SyncOfferSheet extends StatelessWidget {
  const SyncOfferSheet({super.key, required this.count, required this.onSync, required this.onLater});

  /// Agenda events Sorarin holds that Google Calendar never got.
  final int count;
  final VoidCallback onSync;
  final VoidCallback onLater;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.integrationsSyncOfferTitle, style: t.textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(l10n.integrationsSyncOfferBody(count), style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            spacing: 8,
            children: [
              TextButton(onPressed: onLater, child: Text(l10n.integrationsSyncLater)),
              FilledButton(onPressed: onSync, child: Text(l10n.integrationsSyncConfirm)),
            ],
          ),
        ],
      ),
    );
  }
}
