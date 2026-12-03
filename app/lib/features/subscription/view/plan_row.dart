import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../l10n/l10n.dart';
import '../data/subscription_repository.dart';
import 'usage_row.dart';

/// Settings' "Paket": the plan the account is on, and the page that lists the four.
class PlanRow extends StatelessWidget {
  const PlanRow({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Quota?>(
    valueListenable: context.read<SubscriptionRepository>().last,
    builder: (context, q, _) => ListTile(
      leading: const Icon(TablerIcons.crown),
      title: Text(context.l10n.planTitle),
      subtitle: Text(q == null ? context.l10n.authSubscriptionChecking : planName(context.l10n, q.tier)),
      trailing: const Icon(TablerIcons.chevronRight),
      onTap: () => context.push('/plan'),
    ),
  );
}
