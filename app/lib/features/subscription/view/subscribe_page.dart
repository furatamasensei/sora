import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_cubit.dart';
import '../../../core/analytics.dart';
import '../../../l10n/errors.dart';
import '../../../l10n/l10n.dart';
import '../../../ui/voice/orb_size.dart';
import '../../../ui/voice/voice_ring.dart';
import '../bloc/subscribe_cubit.dart';
import '../data/play_store.dart';
import '../data/subscription_repository.dart';

import 'package:sora/core/widgets/edge_fade.dart';

/// The four plans and the way to buy one (specs/024-subscription-tiers). Signed in without a paid plan it is the
/// only screen (`store`: Google Play on Android; null on a computer, where Xendit (IDR) or Dodo (USD) opens its
/// hosted checkout); opened from the app ([embedded]) it is the upgrade page instead.
class SubscribePage extends StatelessWidget {
  const SubscribePage({super.key, this.store, this.embedded = false});
  final SubscriptionStore? store;
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    // Read here: a provider's create runs inside a child's initState, where an inherited lookup that listens throws.
    final language = Localizations.localeOf(context).languageCode;
    return BlocProvider(
      create: (ctx) =>
          SubscribeCubit(ctx.read<SubscriptionRepository>(), store, onActive: ctx.read<AppCubit>().subscribed, analytics: ctx.read<Analytics>())
            ..load(language: language),
      child: _SubscribeView(embedded: embedded),
    );
  }
}

class _SubscribeView extends StatelessWidget {
  const _SubscribeView({required this.embedded});
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return BlocBuilder<SubscribeCubit, SubscribeState>(
      builder: (context, s) {
        final cubit = context.read<SubscribeCubit>();
        final note = switch ((cubit.canBuy, s.waiting, s.options)) {
          (_, true, _) => context.l10n.subscribeWaiting,
          (false, _, null) => context.l10n.subscribeNote,
          (false, _, final options?) when !options.anyAvailable => context.l10n.subscribeProvidersUnavailable,
          // Play gives its own string; a computer shows the provider's price
          (true, _, _) when cubit.hasStore => s.price == null ? context.l10n.subscribeNote : context.l10n.subscribeNoteWithPrice(s.price!),
          (true, _, final options?) when s.price == null => context.l10n.subscribeNoteWithPrice(providerPrice(options, s.provider)),
          (_, _, _) => s.price == null ? context.l10n.subscribeNote : context.l10n.subscribeNoteWithPrice(s.price!),
        };
        final error = s.refusal != null
            ? userError(context.l10n, s.refusal!)
            : switch (s.error) {
                SubscribeError.play => context.l10n.subscribePlayUnavailable,
                SubscribeError.notActive => context.l10n.subscribeNotActive,
                SubscribeError.noneActive => context.l10n.subscribeNoneActive,
                SubscribeError.noConnection => context.l10n.subscribeNoConnection,
                SubscribeError.noPurchase => context.l10n.subscribeNoPurchase,
                SubscribeError.purchaseFailed => context.l10n.subscribePurchaseFailed,
                SubscribeError.browser => context.l10n.subscribeBrowserFailed,
                null => '',
              };
        final body = SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              // the same layout as the sign-in page: a short window scrolls, a tall one pins the buttons down
              child: CustomScrollView(
                slivers: [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(24, embedded ? 8 : 48, 24, 32),
                      child: Column(
                        children: [
                          if (!embedded) ...[
                            VoiceRing(state: VoiceRingState.idle, level: () => 0, size: orbSize(context)),
                            const SizedBox(height: 40),
                            Text('Sora', style: t.headlineSmall),
                            const SizedBox(height: 12),
                          ],
                          Text(note, style: t.bodyLarge, textAlign: TextAlign.center),
                          if (s.options != null && s.options!.tiers.isNotEmpty) ...[
                            const SizedBox(height: 24),
                            _Plans(options: s.options!, selected: s.tier, provider: s.provider, price: s.price, cubit: cubit),
                          ],
                          // a computer's checkout providers; a phone pays through Play
                          if (!cubit.hasStore && cubit.canBuy && s.options != null) ...[
                            const SizedBox(height: 16),
                            _Providers(options: s.options!, selected: s.provider, cubit: cubit),
                          ],
                          if (embedded && s.options != null && s.options!.tiers.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 16),
                              child: Text(
                                context.l10n.planDowngradeNote,
                                textAlign: TextAlign.center,
                                style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                              ),
                            ),
                          if (embedded) const Spacer(),
                          if (!embedded) const Spacer(),
                          if (error.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Text(
                                error,
                                textAlign: TextAlign.center,
                                style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error),
                              ),
                            ),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton(
                              onPressed: s.busy || s.waiting ? null : () => unawaited(cubit.canBuy ? cubit.buy() : cubit.check()),
                              child: Text(
                                s.waiting
                                    ? context.l10n.subscribeWaitingButton
                                    : cubit.canBuy
                                    ? embedded
                                          ? context.l10n.planChangeButton
                                          : context.l10n.subscribeButton
                                    : context.l10n.subscribeCheckAgain,
                              ),
                            ),
                          ),
                          if (cubit.hasStore)
                            TextButton(onPressed: s.busy ? null : () => unawaited(cubit.restore()), child: Text(context.l10n.subscribeRestore)),
                          if (!embedded) TextButton(onPressed: () => unawaited(context.read<AppCubit>().signOut()), child: Text(context.l10n.subscribeSignOut)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        return embedded
            ? Scaffold(
                appBar: FadeAppBar(title: Text(context.l10n.planTitle)),
                body: body,
              )
            : Scaffold(body: body);
      },
    );
  }
}

/// The four plans as a pricing list: badge, what each gives and its monthly price; the current one marked, the chosen one
/// outlined.
class _Plans extends StatelessWidget {
  const _Plans({required this.options, required this.selected, required this.provider, required this.price, required this.cubit});
  final PaymentOptions options;
  final String? selected;
  final String? provider;
  final String? price;
  final SubscribeCubit cubit;

  String _name(BuildContext context, TierOffer offer) => switch (offer.id) {
    'free' => context.l10n.planFree,
    'max' => context.l10n.planMax,
    'ultra' => context.l10n.planUltra,
    _ => context.l10n.planPro,
  };

  String _perks(BuildContext context, TierOffer offer) => switch (offer.id) {
    'free' => context.l10n.planFreePerks,
    'max' => context.l10n.planMaxPerks,
    'ultra' => context.l10n.planUltraPerks,
    _ => context.l10n.planProPerks,
  };

  /// What this plan costs at the provider on screen (Play's own string for the chosen plan on a phone).
  String _price(BuildContext context, TierOffer offer) {
    if (offer.free) return context.l10n.planFreePrice;
    if (cubit.hasStore) {
      return offer.id == selected && price != null ? price! : NumberFormat.simpleCurrency(locale: 'en_US', name: 'USD').format(offer.usd);
    }
    if (provider == 'dodo') {
      return NumberFormat.simpleCurrency(locale: 'en_US', name: 'USD').format(offer.usd);
    }
    return NumberFormat.currency(locale: 'id_ID', symbol: 'Rp', decimalDigits: 0).format(offer.idr);
  }

  @override
  Widget build(BuildContext context) {
    final current = options.tier;
    Widget card(TierOffer offer) {
      final chosen = offer.id == selected;
      final now = offer.id == current;
      final t = Theme.of(context);
      return Semantics(
        selected: chosen,
        button: !offer.free,
        label: _name(context, offer),
        child: Material(
          color: chosen ? t.colorScheme.primaryContainer.withValues(alpha: 0.35) : t.colorScheme.surfaceContainer,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(color: chosen ? t.colorScheme.primary : Colors.transparent, width: 2),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: offer.free ? null : () => unawaited(cubit.selectTier(offer.id)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 16, 10),
              child: Row(
                children: [
                  Image.asset('assets/plans/${offer.id}.png', width: 64, height: 64, excludeFromSemantics: true),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_name(context, offer), style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text(_perks(context, offer), style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                        if (now) ...[
                          const SizedBox(height: 4),
                          Text(context.l10n.planCurrent, style: t.textTheme.labelSmall?.copyWith(color: t.colorScheme.primary)),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  // a long price at a large text size shrinks rather than pushing the row past the edge
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(_price(context, offer), style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                          if (!offer.free) Text(context.l10n.planPerMonth, style: t.textTheme.labelSmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Column(spacing: 10, children: [for (final offer in options.tiers) card(offer)]);
  }
}

/// Desktop/web: the two providers as a choice, with the price each charges.
class _Providers extends StatelessWidget {
  const _Providers({required this.options, required this.selected, required this.cubit});
  final PaymentOptions options;
  final String? selected;
  final SubscribeCubit cubit;

  @override
  Widget build(BuildContext context) {
    final xendit = options.xendit.available;
    final dodo = options.dodo.available;
    if (!xendit || !dodo) {
      final name = xendit ? 'Xendit' : 'Dodo';
      final price = providerPrice(options, xendit ? 'xendit' : 'dodo');
      return Text('$name · $price', style: Theme.of(context).textTheme.bodyMedium);
    }
    return SegmentedButton<String>(
      showSelectedIcon: false,
      segments: [
        ButtonSegment(value: 'xendit', label: Text('Xendit')), // l10n-ignore: brand name
        ButtonSegment(value: 'dodo', label: Text('Dodo')), // l10n-ignore: brand name
      ],
      selected: {selected ?? options.defaultProvider(Localizations.localeOf(context).languageCode) ?? 'xendit'},
      onSelectionChanged: (picked) => cubit.select(picked.first),
    );
  }
}

/// The price a provider charges, in its own currency (never converted).
String providerPrice(PaymentOptions options, String? provider) {
  if (provider == 'dodo') {
    final usd = options.dodo.priceUsd;
    return usd == null ? '' : NumberFormat.simpleCurrency(locale: 'en_US', name: 'USD').format(usd);
  }
  final idr = options.xendit.priceIdr;
  return idr == null ? '' : NumberFormat.currency(locale: 'id_ID', symbol: 'Rp', decimalDigits: 0).format(idr);
}
