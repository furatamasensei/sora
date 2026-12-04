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

/// The only screen of a signed-in account without an active subscription. `store`: Google Play on Android; null on a
/// computer, where Xendit (IDR) or Dodo (USD) opens its hosted checkout and the page waits for the webhook.
class SubscribePage extends StatelessWidget {
  const SubscribePage({super.key, this.store});
  final SubscriptionStore? store;

  @override
  Widget build(BuildContext context) {
    // Read here: a provider's create runs inside a child's initState, where an inherited lookup that listens throws.
    final language = Localizations.localeOf(context).languageCode;
    return BlocProvider(
      create: (ctx) => SubscribeCubit(
        ctx.read<SubscriptionRepository>(),
        store,
        onActive: ctx.read<AppCubit>().subscribed,
        analytics: ctx.read<Analytics>(),
      )..load(language: language),
      child: const _SubscribeView(),
    );
  }
}

class _SubscribeView extends StatelessWidget {
  const _SubscribeView();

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
          (true, _, final options?) when s.price == null =>
            context.l10n.subscribeNoteWithPrice(providerPrice(options, s.provider)),
          (_, _, _) =>
            s.price == null
                ? context.l10n.subscribeNote
                : context.l10n.subscribeNoteWithPrice(s.price!),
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
        return Scaffold(
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                // the same layout as the sign-in page: a short window scrolls, a tall one pins the buttons down
                child: CustomScrollView(
                  slivers: [
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(32, 48, 32, 32),
                        child: Column(
                          children: [
                            VoiceRing(state: VoiceRingState.idle, level: () => 0, size: orbSize(context)),
                            const SizedBox(height: 40),
                            Text('Sora', style: t.headlineSmall),
                            const SizedBox(height: 12),
                            Text(note, style: t.bodyLarge, textAlign: TextAlign.center),
                            if (cubit.canBuy && s.options != null) ...[
                              const SizedBox(height: 20),
                              _Providers(options: s.options!, selected: s.provider, cubit: cubit),
                            ],
                            const Spacer(),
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
                                onPressed: s.busy || s.waiting
                                    ? null
                                    : () => unawaited(cubit.canBuy ? cubit.buy() : cubit.check()),
                                child: Text(
                                  s.waiting
                                      ? context.l10n.subscribeWaitingButton
                                      : cubit.canBuy
                                      ? context.l10n.subscribeButton
                                      : context.l10n.subscribeCheckAgain,
                                ),
                              ),
                            ),
                            if (cubit.hasStore)
                              TextButton(
                                onPressed: s.busy ? null : () => unawaited(cubit.restore()),
                                child: Text(context.l10n.subscribeRestore),
                              ),
                            TextButton(
                              onPressed: () => unawaited(context.read<AppCubit>().signOut()),
                              child: Text(context.l10n.subscribeSignOut),
                            ),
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
      },
    );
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
        ButtonSegment(value: 'xendit', label: Text('Xendit')),
        ButtonSegment(value: 'dodo', label: Text('Dodo')),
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
