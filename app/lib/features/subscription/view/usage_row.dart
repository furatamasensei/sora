import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../l10n/l10n.dart';
import '../data/subscription_repository.dart';

/// Settings' "Pemakaian": how much of this period's quota is used, as a bar and a percentage only (no money, no
/// counts). Hidden without a paid period (team accounts) or a reply.
class UsageRow extends StatelessWidget {
  const UsageRow({super.key});

  @override
  Widget build(BuildContext context) => FutureBuilder<Quota?>(
    future: context.read<SubscriptionRepository>().quota(),
    builder: (context, snap) {
      final q = snap.data;
      if (q == null || !q.active || q.reset == null) return const SizedBox.shrink();
      return ListTile(
        leading: const Icon(TablerIcons.gauge),
        title: Text(context.l10n.subscribeUsage),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: LinearProgressIndicator(value: q.percent / 100),
        ),
        trailing: Text('${q.percent}%'),
      );
    },
  );
}
