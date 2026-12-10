import 'dart:async';

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/core/network/api_client.dart';
import 'package:sora/features/subscription/bloc/subscribe_cubit.dart';
import 'package:sora/features/subscription/data/play_store.dart';
import 'package:sora/features/subscription/data/subscription_repository.dart';

import '../../support/recording_analytics.dart';

class MockRepo extends Mock implements SubscriptionRepository {
  // Play's prices kept on the device between visits: none until a page reads them
  @override
  Map<String, String> playPrices = const {};

  @override
  Future<void> keepPlayPrices(Map<String, String> prices) async => playPrices = prices;
}

/// Play as the test drives it: `bought` adds a purchase to the stream.
class FakeStore implements SubscriptionStore {
  final _purchases = StreamController<StorePurchase>.broadcast();
  final completed = <String>[];
  String? buyer;
  var past = true; // this Play account bought before
  Object? playDown;

  final _notBought = StreamController<bool>.broadcast();
  void closedSheet({required bool cancelled}) => _notBought.add(cancelled);

  @override
  Stream<bool> get notBought => _notBought.stream;

  void bought(String token) =>
      _purchases.add(StorePurchase(token: token, product: storeProduct, complete: () async => completed.add(token)));

  @override
  Stream<StorePurchase> get purchases => _purchases.stream;
  @override
  Future<String?> price(String productId) async => productId == storeProductMax ? 'Rp1.650.000' : 'Rp165.000';
  @override
  Future<bool> buy(String accountId, String productId) async {
    buyer = accountId;
    boughtProduct = productId;
    return true;
  }

  /// The product the last buy() opened.
  String? boughtProduct;

  @override
  Future<bool> restore() async {
    if (playDown != null) throw playDown!;
    if (past) bought('OLD');
    return past;
  }
}

void main() {
  late MockRepo repo;
  late FakeStore store;
  var opened = 0;

  setUp(() {
    repo = MockRepo();
    store = FakeStore();
    opened = 0;
    when(() => repo.accountId()).thenAnswer((_) async => 'acc');
    when(() => repo.payments()).thenAnswer((_) async => null);
    when(() => repo.lastPayments).thenReturn(ValueNotifier(null));
  });

  PaymentOptions providers({bool dodo = true}) => PaymentOptions(active: false, source: null, dodo: PaymentMethod(available: dodo));

  SubscribeCubit cubit() => SubscribeCubit(repo, store, onActive: () async => opened++);

  test('the purchase funnel reaches analytics', () async {
    final seen = RecordingAnalytics();
    when(() => repo.verify('T1', storeProduct)).thenThrow(const SubscriptionError(ApiResponse(403, {})));
    when(() => repo.verify('OLD', storeProduct)).thenAnswer((_) async => const Quota(active: true, percent: 0));
    final c = SubscribeCubit(repo, store, onActive: () async => opened++, analytics: seen);
    await c.load();
    await c.buy();
    store.bought('T1');
    await pumpEventQueue();
    await c.restore();
    await pumpEventQueue();
    expect(seen.events, [
      'subscribe_view',
      'subscribe_start',
      'subscribe_failed',
      'subscribe_restore',
      'subscribe_success',
    ]);
  });

  test('shows the price, buys as this account, and opens the app once the server confirms', () async {
    when(() => repo.verify('T1', storeProduct)).thenAnswer((_) async => const Quota(active: true, percent: 0));
    final c = cubit();
    await c.load();
    expect(c.state.price, 'Rp165.000');
    await c.buy();
    expect(store.buyer, 'acc');
    store.bought('T1');
    await pumpEventQueue();
    expect(opened, 1);
    expect(store.completed, ['T1']);
    expect(c.state.upgraded, 'pro');
    expect(c.state.busy, false);
  });

  test('a purchase the server refuses stays uncompleted and says why', () async {
    when(() => repo.verify('T1', storeProduct)).thenThrow(const SubscriptionError(ApiResponse(403, {})));
    final c = cubit();
    store.bought('T1');
    await pumpEventQueue();
    expect((opened, c.state.refusal?.status), (0, 403));
    expect(store.completed, isEmpty);
  });

  test('restore hands an earlier purchase to the server', () async {
    when(() => repo.verify('OLD', storeProduct)).thenAnswer((_) async => const Quota(active: true, percent: 0));
    final c = cubit();
    await c.restore();
    await pumpEventQueue();
    expect(opened, 1);
  });

  test('closing the Play sheet gives the buttons back; a Play failure says so', () async {
    final c = cubit();
    await c.buy();
    store.closedSheet(cancelled: true);
    await pumpEventQueue();
    expect((c.state.busy, c.state.error), (false, null));
    await c.buy();
    store.closedSheet(cancelled: false);
    await pumpEventQueue();
    expect((c.state.busy, c.state.error), (false, SubscribeError.purchaseFailed));
    expect(opened, 0);
  });

  test('restore with nothing to restore, or Play down, gives the buttons back with the reason', () async {
    final c = cubit();
    store.past = false;
    await c.restore();
    expect((c.state.busy, c.state.error), (false, SubscribeError.noPurchase));
    store.playDown = Exception('BillingResponse.serviceUnavailable');
    await c.restore();
    expect((c.state.busy, c.state.error), (false, SubscribeError.play));
    expect(opened, 0);
  });

  test('a phone reads the four plans from the server too (the plan page was empty without them)', () async {
    const plans = [
      TierOffer(id: 'free', usd: 0, play: ''),
      TierOffer(id: 'pro', usd: 10, play: storeProductPro),
    ];
    final options = PaymentOptions(
      active: false,
      source: null,
      dodo: const PaymentMethod(available: true),
      tiers: plans,
    );
    when(() => repo.payments()).thenAnswer((_) async => options);
    final c = cubit();
    await c.load();
    expect(c.state.options?.tiers, plans);
    expect(c.state.tier, 'pro');
  });

  test('desktop: Dodo is the only provider', () async {
    final options = providers();
    when(() => repo.payments()).thenAnswer((_) async => options);
    final c = SubscribeCubit(repo, null, onActive: () async => opened++);
    await c.load();
    expect(c.canBuy, true);
  });

  test('desktop: Dodo unavailable leaves nothing to buy', () async {
    when(() => repo.payments()).thenAnswer((_) async => providers(dodo: false));
    final c = SubscribeCubit(repo, null, onActive: () async => opened++);
    await c.load();
    expect(c.canBuy, false);
    await c.buy();
    expect((opened, c.state.busy), (0, false));
  });

  test('a plan billed on the other platform is changed there, never bought twice', () async {
    PaymentOptions paid(String? source) =>
        PaymentOptions(active: true, source: source, tier: 'pro', dodo: const PaymentMethod(available: true));

    when(() => repo.payments()).thenAnswer((_) async => paid('dodo'));
    final phone = cubit();
    await phone.load();
    expect((phone.billedElsewhere, phone.canBuy), ('dodo', false));
    await phone.buy();
    expect(store.boughtProduct, isNull, reason: 'a Dodo subscriber is not sent to Google Play');

    when(() => repo.payments()).thenAnswer((_) async => paid('play'));
    final computer = SubscribeCubit(repo, null, onActive: () async {}, openUrl: (_) async => true);
    await computer.load();
    expect((computer.billedElsewhere, computer.canBuy), ('play', false));
    await computer.buy();
    verifyNever(() => repo.checkoutSubscription(tier: any(named: 'tier')));

    final samePhone = cubit();
    when(() => repo.payments()).thenAnswer((_) async => paid('play'));
    await samePhone.load();
    expect(samePhone.billedElsewhere, isNull, reason: 'a Play plan is changed on the phone');
    when(() => repo.payments()).thenAnswer((_) async => paid(null));
    final team = cubit();
    await team.load();
    expect(team.billedElsewhere, isNull, reason: 'a free team account has no billing platform');

    when(() => repo.payments()).thenAnswer(
      (_) async => const PaymentOptions(active: true, source: 'play', dodo: PaymentMethod(available: true)),
    );
    final lapsed = SubscribeCubit(repo, null, onActive: () async {}, openUrl: (_) async => true);
    await lapsed.load();
    expect((lapsed.billedElsewhere, lapsed.canBuy), (null, true), reason: 'a Free account with an old Play row can buy here');
  });

  test('desktop: buying opens the checkout and continues when the webhook activates the account', () async {
    var openedUrl = '';
    var calls = 0;
    when(() => repo.payments()).thenAnswer((_) async => providers());
    when(() => repo.checkoutSubscription(tier: 'pro')).thenAnswer((_) async => 'https://dodo.test/x');
    when(() => repo.quota(force: any(named: 'force'))).thenAnswer((_) async {
      calls++;
      return Quota(active: true, percent: 0, tier: calls > 1 ? 'pro' : 'free');
    });
    final c = SubscribeCubit(
      repo,
      null,
      onActive: () async => opened++,
      openUrl: (url) async {
        openedUrl = url.toString();
        return true;
      },
      pollEvery: const Duration(milliseconds: 5),
    );
    await c.load();
    await c.buy();
    expect(openedUrl, 'https://dodo.test/x');
    expect(c.state.waiting, true);
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(opened, 1);
    expect(c.state.waiting, false, reason: 'the plan page no longer waits once the plan is open');
    expect(c.state.upgraded, 'pro', reason: 'the page thanks the buyer for the plan now open');
  });

  test('desktop: a browser that will not open, or a refused checkout, says why', () async {
    when(() => repo.payments()).thenAnswer((_) async => providers());
    when(() => repo.checkoutSubscription(tier: 'pro')).thenAnswer((_) async => 'https://dodo.test/x');
    final closed = SubscribeCubit(repo, null, onActive: () async => opened++, openUrl: (_) async => false);
    await closed.load();
    await closed.buy();
    expect(closed.state.error, SubscribeError.browser);
    when(() => repo.checkoutSubscription(tier: 'pro')).thenThrow(const SubscriptionError(ApiResponse(409, {'code': 'already_active'})));
    final refused = SubscribeCubit(repo, null, onActive: () async => opened++, openUrl: (_) async => true);
    await refused.load();
    await refused.buy();
    expect(refused.state.refusal?.status, 409);
    expect(opened, 0);
  });

  test('without a store (computer): "Cek lagi" opens the app once the phone bought it', () async {
    when(() => repo.quota(force: any(named: 'force'))).thenAnswer((_) async => const Quota(active: false, percent: 0));
    final c = SubscribeCubit(repo, null, onActive: () async => opened++);
    await c.check();
    expect((opened, c.state.error), (0, SubscribeError.noneActive));
    when(() => repo.quota(force: any(named: 'force'))).thenAnswer((_) async => const Quota(active: true, percent: 0));
    await c.check();
    expect(opened, 1);
  });
test('choosing Max buys that plan: Play product on a phone, the tier on a computer', () async {
    const plans = [
      TierOffer(id: 'free', usd: 0, play: ''),
      TierOffer(id: 'pro', usd: 10, play: storeProductPro),
      TierOffer(id: 'max', usd: 100, play: storeProductMax),
      TierOffer(id: 'ultra', usd: 200, play: storeProductUltra),
    ];
    final options = PaymentOptions(
      active: true,
      source: null,
      tier: 'pro',
      dodo: const PaymentMethod(available: true),
      tiers: plans,
    );
    final phone = cubit();
    await phone.load();
    expect(phone.state.tier, 'pro');
    await phone.selectTier('max');
    expect(phone.state.price, 'Rp1.650.000');
    await phone.buy();
    expect(store.boughtProduct, storeProductMax);

    when(() => repo.payments()).thenAnswer((_) async => options);
    when(() => repo.checkoutSubscription(tier: 'max')).thenAnswer((_) async => 'https://dodo.test/x');
    final computer = SubscribeCubit(repo, null, onActive: () async {}, openUrl: (_) async => true);
    await computer.load();
    expect(computer.state.tier, 'pro', reason: 'the current plan first');
    await computer.selectTier('max');
    await computer.buy();
    expect(computer.state.tier, 'max');
  });}
