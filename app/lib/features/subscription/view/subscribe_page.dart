import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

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
        final cards = s.options != null && s.options!.tiers.isNotEmpty;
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
                          // the title and cards sit centred between the top and the buttons
                          if (embedded) const Spacer(),
                          if (!embedded) ...[
                            VoiceRing(state: VoiceRingState.idle, level: () => 0, size: orbSize(context)),
                            const SizedBox(height: 40),
                            Text('Sora', style: t.headlineSmall),
                            const SizedBox(height: 12),
                          ],
                          Text(
                            context.l10n.planHeadline,
                            style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 24),
                          // while the plans load, their room is kept: nothing below jumps when the cards arrive
                          if (cards)
                            _Plans(options: s.options!, provider: s.provider, prices: s.prices, busy: s.busy || s.waiting, cubit: cubit)
                          else if (s.options == null)
                            const _PlansLoading(),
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
                          // the cards carry their own buttons; this one is for checking again or a payment in progress
                          if (!cards || s.waiting || !cubit.canBuy)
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

/// The plans as a carousel of cards, as on a pricing page: Free, Pro, and Max/Ultra on one card with a quota-multiple
/// switch. Swiping only browses; each card's own button buys its plan.
class _Plans extends StatefulWidget {
  const _Plans({required this.options, required this.provider, required this.prices, required this.busy, required this.cubit});
  final PaymentOptions options;
  final String? provider;
  final Map<String, String> prices;
  final bool busy;
  final SubscribeCubit cubit;

  /// The carousel's one fixed height (a carousel cannot size to its tallest card); a large text size scrolls inside.
  static double height(BuildContext context) => 300 + 260 * MediaQuery.textScalerOf(context).scale(16) / 16;

  /// The dots under it, with their gap.
  static const dots = 18.0;

  @override
  State<_Plans> createState() => _PlansState();
}

class _PlansState extends State<_Plans> {
  /// How many times Pro's quota [tier] carries: the server sizes a quota by price, so it is the price ratio.
  static String _times(PaymentOptions o, String tier) {
    final pro = o.offer('pro')?.usd ?? 0;
    final it = o.offer(tier)?.usd ?? 0;
    return pro > 0 ? (it / pro).round().toString() : '';
  }

  /// The Max/Ultra card's switch.
  late String _big = widget.options.tier == 'ultra' ? 'ultra' : 'max';
  late final PageController _pages = PageController(viewportFraction: 0.86, initialPage: _start);
  late int _page = _start;

  /// Opens on the current plan's card (Pro for a Free account).
  int get _start => switch (widget.options.tier) {
    'max' || 'ultra' => 2,
    'pro' => 1,
    _ => widget.options.active ? 0 : 1,
  };

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  String _name(BuildContext context, String id) => switch (id) {
    'free' => context.l10n.planFree,
    'max' => context.l10n.planMax,
    'ultra' => context.l10n.planUltra,
    _ => context.l10n.planPro,
  };

  /// What a plan costs here: Play's string on a phone, else the provider's currency.
  String _price(BuildContext context, TierOffer offer) {
    if (offer.free) return context.l10n.planFreePrice;
    final play = widget.prices[offer.id];
    if (play != null) return play;
    // a plan Play has no price for yet follows the currency Play shows the others in, so the cards never mix
    final rupiah = widget.prices.values.any((p) => p.contains('Rp'));
    if ((widget.cubit.hasStore && !rupiah) || widget.provider == 'dodo') {
      return NumberFormat.simpleCurrency(locale: 'en_US', name: 'USD', decimalDigits: 0).format(offer.usd);
    }
    return NumberFormat.currency(locale: 'id_ID', symbol: 'Rp', decimalDigits: 0).format(offer.idr);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final o = widget.options;
    final free = o.offer('free'), pro = o.offer('pro'), big = o.offer(_big);
    final cards = [
      if (free != null)
        _card(context, offer: free, title: l.planFree, tagline: l.planFreeTagline, heading: null, features: [l.planFreeF1, l.planFreeF2, l.planFreeF3]),
      if (pro != null)
        _card(
          context,
          offer: pro,
          title: l.planPro,
          tagline: l.planProTagline,
          heading: l.planEverythingFree,
          features: [l.planProF1, l.planProF2, l.planProF3],
        ),
      if (big != null)
        _card(
          context,
          offer: big,
          title: l.planMaxUltraTitle,
          tagline: l.planMaxUltraTagline,
          heading: l.planEverythingPro,
          features: [l.planMaxF1(_times(o, 'max'), _times(o, 'ultra')), l.planMaxF2, l.planMaxF3],
          // the switch between the two big plans, named by how many times Pro's quota each carries
          toggle: SegmentedButton<String>(
            showSelectedIcon: false,
            segments: [
              if (o.offer('max') != null) ButtonSegment(value: 'max', label: Text('${_times(o, 'max')}×')),
              if (o.offer('ultra') != null) ButtonSegment(value: 'ultra', label: Text('${_times(o, 'ultra')}×')),
            ],
            selected: {_big},
            onSelectionChanged: (v) => setState(() => _big = v.first),
          ),
        ),
    ];
    return Column(
      children: [
        // the carousel runs edge to edge, past the page's 24 dp side padding, so the next card peeks in uncut
        CustomSingleChildLayout(
          delegate: _Bleed(side: 24, height: _Plans.height(context)),
          child: PageView(
            controller: _pages,
            onPageChanged: (i) => setState(() => _page = i),
            children: [for (final c in cards) Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: c)],
          ),
        ),
        const SizedBox(height: _Plans.dots - 6),
        // where the carousel is: one dot per card
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < cards.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: i == _page ? 18 : 6,
                height: 6,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(3),
                  color: i == _page ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _card(
    BuildContext context, {
    required TierOffer offer,
    required String title,
    required String tagline,
    required String? heading,
    required List<String> features,
    Widget? toggle,
  }) {
    final t = Theme.of(context);
    final c = t.colorScheme;
    final l = context.l10n;
    final current = offer.id == widget.options.tier && (offer.free || widget.options.active);
    final label = current
        ? l.planCurrent
        : offer.free
        ? l.planFreeForever
        : l.planChoose(_name(context, offer.id));
    return Semantics(
      container: true,
      label: _name(context, offer.id),
      child: Material(
        color: c.surfaceContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
          side: BorderSide(color: current ? c.primary : Colors.transparent, width: 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Image.asset(
                    'assets/plans/${offer.id}.png',
                    width: 64,
                    height: 64,
                    cacheWidth: (64 * (MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0)).round().clamp(32, 512),
                    excludeFromSemantics: true,
                  ),
                  const Spacer(),
                  ?toggle,
                ],
              ),
              const SizedBox(height: 12),
              Text(title, style: t.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
              Text(tagline, style: t.textTheme.bodyMedium?.copyWith(color: c.onSurfaceVariant)),
              const SizedBox(height: 16),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.end,
                spacing: 6,
                children: [
                  Text(_price(context, offer), style: t.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
                  if (!offer.free)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(l.planPerMonth, style: t.textTheme.bodySmall?.copyWith(color: c.onSurfaceVariant)),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: current || offer.free || widget.busy ? null : () => unawaited(widget.cubit.choose(offer.id)),
                  child: Text(label),
                ),
              ),
              if (!offer.free) ...[
                const SizedBox(height: 8),
                Center(
                  child: Text(l.planNoCommitment, style: t.textTheme.labelSmall?.copyWith(color: c.onSurfaceVariant)),
                ),
              ],
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Divider(height: 1, color: t.dividerColor),
              ),
              if (heading != null) ...[Text(heading, style: t.textTheme.labelLarge?.copyWith(color: c.onSurfaceVariant)), const SizedBox(height: 8)],
              for (final f in features)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(TablerIcons.check, size: 18, color: c.primary),
                      const SizedBox(width: 10),
                      Expanded(child: Text(f, style: t.textTheme.bodyMedium)),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The carousel's shape while the plans load: the cards' surfaces, empty, at the same size and place.
class _PlansLoading extends StatelessWidget {
  const _PlansLoading();

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme.surfaceContainer;
    Widget card() => DecoratedBox(
      decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(28)),
    );
    return Column(
      children: [
        CustomSingleChildLayout(
          delegate: _Bleed(side: 24, height: _Plans.height(context)),
          // as the PageView lays out at 0.86 of the width: the card, and the next one peeking in
          child: LayoutBuilder(
            builder: (context, box) {
              final w = box.maxWidth * 0.86;
              return Stack(
                children: [
                  // the carousel opens on a middle card, so one peeks in on each side
                  Positioned(left: (box.maxWidth - w) / 2 - w + 6, width: w - 12, top: 0, bottom: 0, child: card()),
                  Positioned(left: (box.maxWidth - w) / 2 + 6, width: w - 12, top: 0, bottom: 0, child: card()),
                  Positioned(left: (box.maxWidth + w) / 2 + 6, width: w - 12, top: 0, bottom: 0, child: card()),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: _Plans.dots),
      ],
    );
  }
}

/// Lays its child out [side] wider on each side than the room it is given, at a fixed [height].
class _Bleed extends SingleChildLayoutDelegate {
  const _Bleed({required this.side, required this.height});
  final double side;
  final double height;

  @override
  Size getSize(BoxConstraints constraints) => Size(constraints.maxWidth, height);

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => BoxConstraints.tightFor(width: constraints.maxWidth + 2 * side, height: height);

  @override
  Offset getPositionForChild(Size size, Size childSize) => Offset(-side, 0);

  @override
  bool shouldRelayout(_Bleed old) => old.side != side || old.height != height;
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
