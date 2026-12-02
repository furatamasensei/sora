import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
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
/// computer, where the subscription is bought on the phone.
class SubscribePage extends StatelessWidget {
  const SubscribePage({super.key, this.store});
  final SubscriptionStore? store;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (ctx) => SubscribeCubit(
      ctx.read<SubscriptionRepository>(),
      store,
      onActive: ctx.read<AppCubit>().subscribed,
      analytics: ctx.read<Analytics>(),
    )..load(),
    child: const _SubscribeView(),
  );
}

class _SubscribeView extends StatelessWidget {
  const _SubscribeView();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return BlocBuilder<SubscribeCubit, SubscribeState>(
      builder: (context, s) {
        final cubit = context.read<SubscribeCubit>();
        final note = !cubit.canBuy
            ? context.l10n.subscribeNoteDesktop
            : s.price == null
            ? context.l10n.subscribeNote
            : context.l10n.subscribeNoteWithPrice(s.price!);
        final error = s.refusal != null
            ? userError(context.l10n, s.refusal!)
            : switch (s.error) {
                SubscribeError.play => context.l10n.subscribePlayUnavailable,
                SubscribeError.notActive => context.l10n.subscribeNotActive,
                SubscribeError.noneActive => context.l10n.subscribeNoneActive,
                SubscribeError.noConnection => context.l10n.subscribeNoConnection,
                SubscribeError.noPurchase => context.l10n.subscribeNoPurchase,
                SubscribeError.purchaseFailed => context.l10n.subscribePurchaseFailed,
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
                                onPressed: s.busy ? null : () => unawaited(cubit.canBuy ? cubit.buy() : cubit.check()),
                                child: Text(
                                  cubit.canBuy ? context.l10n.subscribeButton : context.l10n.subscribeCheckAgain,
                                ),
                              ),
                            ),
                            if (cubit.canBuy)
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
