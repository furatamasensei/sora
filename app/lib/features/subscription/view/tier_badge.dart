import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';

/// A small pill on a row a Free account cannot open yet; tapping the row offers the plans instead.
class TierBadge extends StatelessWidget {
  const TierBadge({super.key});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.primaryContainer,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      context.l10n.planBadge,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onPrimaryContainer),
    ),
  );
}
