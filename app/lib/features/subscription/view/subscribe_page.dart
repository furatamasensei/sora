import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_cubit.dart';
import '../../../core/analytics.dart';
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
        final note = cubit.canBuy
            ? 'Berlangganan untuk memakai Sora${s.price == null ? '' : ' — ${s.price} per bulan'}.'
            : 'Berlangganan lewat app Sorarin di Android, lalu tekan Cek lagi.';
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
                            if (s.error.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Text(s.error, textAlign: TextAlign.center, style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error)),
                              ),
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton(
                                onPressed: s.busy ? null : () => unawaited(cubit.canBuy ? cubit.buy() : cubit.check()),
                                child: Text(cubit.canBuy ? 'Berlangganan' : 'Cek lagi'),
                              ),
                            ),
                            if (cubit.canBuy)
                              TextButton(onPressed: s.busy ? null : () => unawaited(cubit.restore()), child: const Text('Pulihkan pembelian')),
                            TextButton(onPressed: () => unawaited(context.read<AppCubit>().signOut()), child: const Text('Keluar')),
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
