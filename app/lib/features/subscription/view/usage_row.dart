import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../l10n/l10n.dart';
import '../data/subscription_repository.dart';

/// Settings' "Pemakaian": the plan, how much of this period's quota is used (a bar and a percentage only, no money,
/// no counts), and on the Free tier what is left of today's messages.
class UsageRow extends StatefulWidget {
  const UsageRow({super.key, this.refresh = true});

  /// Reads the quota afresh when shown (false: the page around it already does).
  final bool refresh;

  @override
  State<UsageRow> createState() => _UsageRowState();
}

class _UsageRowState extends State<UsageRow> {
  late final _repo = context.read<SubscriptionRepository>();

  @override
  void initState() {
    super.initState();
    // drawn from the last read; refreshed once per opening (it re-read on every rebuild of the settings page)
    if (widget.refresh) unawaited(_repo.quota());
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Quota?>(
    valueListenable: _repo.last,
    builder: (context, q, _) {
      if (q == null) return const SizedBox.shrink();
      final t = Theme.of(context);
      // a server still on daily caps: what is left of today's messages; a monthly Free allowance shows as below
      if (!q.paid && q.dailyLeft != null) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 24, 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(TablerIcons.gauge, color: t.colorScheme.onSurfaceVariant),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(planName(context.l10n, q.tier), style: t.textTheme.bodyLarge),
                    const SizedBox(height: 4),
                    Text(
                      q.dailyLeft == null
                          ? context.l10n.planFreeUnlimited
                          : context.l10n.planFreeLeft(q.dailyLeft!),
                      style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                    ),
                    if (q.bonus > 0)
                      Text(
                        context.l10n.referralBonusActive(q.bonus * 50),
                        style: t.textTheme.bodySmall?.copyWith(
                          color: t.colorScheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      }
      if (!q.active || q.reset == null) return const SizedBox.shrink();
      // nearly used up: the bar and number turn to the warning colour
      final tone = q.percent >= 90 ? t.colorScheme.error : t.colorScheme.primary;
      final date = DateFormat.MMMd(Localizations.localeOf(context).toLanguageTag()).format(q.reset!);
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 24, 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(TablerIcons.gauge, color: t.colorScheme.onSurfaceVariant),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(context.l10n.subscribeUsage, style: t.textTheme.bodyLarge)),
                      Text(
                        '${q.percent}%',
                        style: t.textTheme.titleMedium?.copyWith(
                          color: tone,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    context.l10n.planCurrentName(planName(context.l10n, q.tier)),
                    style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 10),
                  LinearProgressIndicator(
                    value: q.percent / 100,
                    minHeight: 8,
                    borderRadius: BorderRadius.circular(4),
                    color: tone,
                    backgroundColor: t.colorScheme.surfaceContainerHighest,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    context.l10n.subscribeUsageRefill(date),
                    style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                  ),
                  if (q.bonus > 0)
                    Text(
                      context.l10n.referralBonusActive(q.bonus * 50),
                      style: t.textTheme.bodySmall?.copyWith(
                        color: t.colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// A plan's name in the app's language.
String planName(AppLocalizations l, String tier) => switch (tier) {
  'free' => l.planFree,
  'max' => l.planMax,
  'ultra' => l.planUltra,
  _ => l.planPro,
};