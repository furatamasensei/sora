import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/analytics.dart';
import '../../../core/widgets/readable.dart';
import '../../../l10n/errors.dart';
import '../../../l10n/l10n.dart';
import '../bloc/credits_cubit.dart';
import '../data/subscription_repository.dart';
import 'package:sora/core/widgets/edge_fade.dart';

/// Extra AI budget bought with QRIS (desktop/web only; Android stays on Play).
class CreditsPage extends StatelessWidget {
  const CreditsPage({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (ctx) => CreditsCubit(
      ctx.read<SubscriptionRepository>(),
      analytics: ctx.read<Analytics>(),
      onPaid: () async {
        await ctx.read<SubscriptionRepository>().quota();
      },
    )..load(),
    child: const _CreditsView(),
  );
}

class _CreditsView extends StatelessWidget {
  const _CreditsView();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: FadeAppBar(title: Text(context.l10n.creditsTitle)),
      body: BlocBuilder<CreditsCubit, CreditsState>(
        builder: (context, s) {
          final cubit = context.read<CreditsCubit>();
          final options = s.options;
          return Readable(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 20),
                  child: Text(context.l10n.creditsNote, style: t.textTheme.bodyMedium),
                ),
                if (options == null)
                  const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (!options.xendit.available || options.packs.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      context.l10n.creditsUnavailable,
                      style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                    ),
                  )
                else if (s.order == null)
                  _Packs(options: options, selected: s.selected, cubit: cubit)
                else
                  _Qr(order: s.order!, status: s.status, idr: s.selected, cubit: cubit),
                if (s.refusal != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
                    child: Text(
                      userError(context.l10n, s.refusal!),
                      textAlign: TextAlign.center,
                      style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.error),
                    ),
                  ),
                if (options != null && options.xendit.available && options.packs.isNotEmpty && s.order == null) ...[
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: s.busy ? null : () => unawaited(cubit.buy()),
                    child: Text(context.l10n.creditsBuy),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Packs extends StatelessWidget {
  const _Packs({required this.options, required this.selected, required this.cubit});
  final PaymentOptions options;
  final int? selected;
  final CreditsCubit cubit;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Material(
      color: t.colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (final (i, pack) in options.packs.indexed) ...[
            if (i > 0) Divider(height: 1, indent: 56, color: t.dividerColor),
            ListTile(
              leading: Icon(
                selected == pack.idr ? TablerIcons.circleCheckFilled : TablerIcons.circle,
                color: selected == pack.idr ? t.colorScheme.primary : t.colorScheme.onSurfaceVariant,
              ),
              title: Text(
                NumberFormat.currency(locale: 'id_ID', symbol: 'Rp', decimalDigits: 0).format(pack.idr),
                style: t.textTheme.titleMedium,
              ),
              subtitle: Text(context.l10n.creditsPackSubtitle),
              onTap: () => cubit.select(pack.idr),
            ),
          ],
        ],
      ),
    );
  }
}

class _Qr extends StatelessWidget {
  const _Qr({required this.order, required this.status, required this.idr, required this.cubit});
  final Checkout order;
  final CreditStatus? status;
  final int? idr;
  final CreditsCubit cubit;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final paid = status?.paid == true;
    final expired = status?.expired == true;
    return Column(
      children: [
        if (!paid && !expired)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
            child: QrImageView(data: order.qr!, version: QrVersions.auto, size: 220, backgroundColor: Colors.white),
          ),
        const SizedBox(height: 16),
        Text(
          paid
              ? context.l10n.creditsPaid
              : expired
              ? context.l10n.creditsExpired
              : context.l10n.creditsScan,
          textAlign: TextAlign.center,
          style: t.textTheme.bodyLarge?.copyWith(
            color: paid ? t.colorScheme.primary : expired ? t.colorScheme.error : null,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          idr == null ? '' : NumberFormat.currency(locale: 'id_ID', symbol: 'Rp', decimalDigits: 0).format(idr),
          style: t.textTheme.titleLarge,
        ),
        const SizedBox(height: 16),
        if (paid || expired)
          FilledButton.tonal(
            onPressed: () => expired ? cubit.reset() : Navigator.of(context).maybePop(),
            child: Text(expired ? context.l10n.creditsRetry : context.l10n.creditsDone),
          )
        else
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(width: 10),
              Text(context.l10n.creditsWaiting, style: t.textTheme.bodySmall),
            ],
          ),
      ],
    );
  }
}
