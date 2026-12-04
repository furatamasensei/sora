import 'package:shared_preferences/shared_preferences.dart';

import 'dart:convert';
import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/analytics.dart';
import '../../../core/network/api_client.dart';
import '../data/play_store.dart';
import '../data/subscription_repository.dart';

/// What went wrong here, worded by the page; a server refusal keeps its response instead ([refusal]).
enum SubscribeError { play, notActive, noneActive, noConnection, noPurchase, purchaseFailed, browser }

class SubscribeState extends Equatable {
  const SubscribeState({
    this.price,
    this.prices = const {},
    this.busy = false,
    this.waiting = false,
    this.error,
    this.refusal,
    this.options,
    this.provider,
    this.tier,
  });

  /// Play's price in the buyer's currency for the selected plan; null until loaded (or on a computer).
  final String? price;

  /// Android: Play's price of every paid plan, by tier, for the plan cards; empty on a computer.
  final Map<String, String> prices;
  final bool busy;

  /// The browser is open and the page is polling for the webhook to activate the account.
  final bool waiting;
  final SubscribeError? error;

  /// The server's refusal of a purchase.
  final ApiResponse? refusal;

  /// Desktop/web: what the server offers (null while loading or offline).
  final PaymentOptions? options;

  /// Desktop/web: the chosen provider (`xendit` or `dodo`).
  final String? provider;

  /// The chosen plan (`pro`, `max`, `ultra`).
  final String? tier;

  SubscribeState copyWith({
    String? price,
    Map<String, String>? prices,
    bool? busy,
    bool? waiting,
    SubscribeError? error,
    ApiResponse? refusal,
    PaymentOptions? options,
    String? provider,
    String? tier,
  }) => SubscribeState(
    price: price ?? this.price,
    prices: prices ?? this.prices,
    busy: busy ?? this.busy,
    waiting: waiting ?? this.waiting,
    error: error ?? this.error,
    refusal: refusal ?? this.refusal,
    options: options ?? this.options,
    provider: provider ?? this.provider,
    tier: tier ?? this.tier,
  );

  @override
  List<Object?> get props => [price, prices, busy, waiting, error, refusal, options, provider, tier];
}

/// The subscribe screen: buy or restore on Android (`store`), or pick Xendit/Dodo, open their hosted checkout in
/// the browser, and poll until the webhook activates the account on a computer.
class SubscribeCubit extends Cubit<SubscribeState> {
  SubscribeCubit(
    this._repo,
    this._store, {
    required this.onActive,
    this._analytics = const NoAnalytics(),
    Future<bool> Function(Uri url)? openUrl,
    this.pollEvery = const Duration(seconds: 3),
    this.pollFor = const Duration(minutes: 5),
  }) : _openUrl = openUrl ?? _openInBrowser,
       super(const SubscribeState()) {
    _sub = _store?.purchases.listen(_purchased);
    _notBought = _store?.notBought.listen((cancelled) {
      if (!isClosed) emit(_idle(error: cancelled ? null : SubscribeError.purchaseFailed));
    });
  }

  final SubscriptionRepository _repo;
  final SubscriptionStore? _store;
  final Analytics _analytics;
  final Future<bool> Function(Uri url) _openUrl;

  /// How often the page asks the server while a checkout is open, and how long it keeps asking.
  final Duration pollEvery;
  final Duration pollFor;

  /// The account is open now: the app moves on.
  final Future<void> Function() onActive;
  StreamSubscription<StorePurchase>? _sub;
  StreamSubscription<bool>? _notBought;
  Timer? _poll;

  bool get canBuy => _store != null || state.provider != null;

  /// Android (Play) vs a computer (hosted checkout); the page hides "Restore purchase" without a store.
  bool get hasStore => _store != null;

  /// An action starts: buttons off, the last reason cleared; the price, plans and choices stay.
  SubscribeState get _busy =>
      SubscribeState(price: state.price, prices: state.prices, options: state.options, provider: state.provider, tier: state.tier, busy: true);

  /// An action ended without opening the app: buttons back, with its reason (none when the buyer just closed it).
  SubscribeState _idle({SubscribeError? error, ApiResponse? refusal}) => SubscribeState(
    price: state.price,
    prices: state.prices,
    options: state.options,
    provider: state.provider,
    tier: state.tier,
    error: error,
    refusal: refusal,
  );

  static Future<bool> _openInBrowser(Uri url) => launchUrl(url, mode: LaunchMode.externalApplication);

  /// Android: Play's price for the chosen plan; a computer: the providers the server offers, with the locale's
  /// default chosen and the current plan preselected.
  /// Play's prices from the last visit, kept on the device so the cards draw their final text at once.
  static Map<String, String> _lastPrices = const {};
  static const _pricesKey = 'play_prices';

  static Future<Map<String, String>> _readPrices() async {
    final raw = (await SharedPreferences.getInstance()).getString(_pricesKey);
    if (raw == null) return const {};
    try {
      return (jsonDecode(raw) as Map).cast<String, String>();
    } on Object {
      return const {}; // an unreadable copy is only a slower first draw
    }
  }

  static Future<void> _writePrices(Map<String, String> prices) async {
    if (prices.isNotEmpty) await (await SharedPreferences.getInstance()).setString(_pricesKey, jsonEncode(prices));
  }

  Future<void> load({String language = 'en'}) async {
    _analytics.event('subscribe_view');
    // the page draws the last read at once (prefetched when the account was found locked), then refreshes it
    final cached = _repo.lastPayments.value;
    if (_store != null && _lastPrices.isEmpty) _lastPrices = await _readPrices();
    if (isClosed) return;
    // a phone shows the cards only with Play's prices: drawn first with the server's and swapped after, every price
    // changed width under the reader. The last Play prices are kept, so a later visit draws the final text at once.
    if (cached != null && (_store == null || _lastPrices.isNotEmpty)) {
      final tier = cached.defaultTier()?.id;
      emit(SubscribeState(options: cached, prices: _lastPrices, provider: cached.defaultProvider(language), tier: tier));
    }
    // the plans come from the server on a phone too: only the chosen plan's price comes from Play
    final options = await _repo.payments();
    if (isClosed) return;
    final shown = options ?? cached;
    final tier = shown?.defaultTier()?.id ?? 'pro';
    final price = await _store?.price(_product(tier));
    final prices = <String, String>{
      if (_store case final store?)
        for (final o in shown?.tiers ?? const <TierOffer>[])
          if (!o.free) o.id: ?await store.price(_product(o.id)),
    };
    _lastPrices = prices;
    unawaited(_writePrices(prices));
    if (isClosed) return;
    emit(SubscribeState(price: price, prices: prices, options: shown, provider: shown?.defaultProvider(language), tier: tier));
  }

  /// Desktop/web: the buyer picked the other provider.
  void select(String provider) {
    if (state.provider == provider) return;
    emit(state.copyWith(provider: provider));
  }

  /// The buyer picked another plan: Play's price moves with it.
  Future<void> selectTier(String tier) async {
    if (state.tier == tier) return;
    final price = await _store?.price(_product(tier));
    if (!isClosed) emit(state.copyWith(tier: tier, price: price));
  }

  /// A plan card's button: that plan, bought at once (Play on a phone, the chosen provider's checkout on a computer).
  Future<void> choose(String tier) async {
    await selectTier(tier);
    if (isClosed) return;
    await (canBuy ? buy() : check());
  }

  /// The Play product id of a plan, as the server sells it (`sora_bulanan`, `sora_max`, `sora_ultra`).
  String _product(String tier) {
    final offer = state.options?.offer(tier);
    if (offer != null && offer.play.isNotEmpty) return offer.play;
    return switch (tier) {
      'max' => storeProductMax,
      'ultra' => storeProductUltra,
      _ => storeProductPro,
    };
  }

  Future<void> buy() async {
    if (_store == null) return _buyExternal();
    final id = await _repo.accountId();
    final store = _store;
    if (id == null) return;
    emit(_busy);
    _analytics.event('subscribe_start');
    if (!await store.buy(id, _product(state.tier ?? 'pro')) && !isClosed) {
      emit(_idle(error: SubscribeError.play));
    }
  }

  /// Desktop/web: open the provider's page for the chosen plan, then poll until its webhook has activated it.
  Future<void> _buyExternal() async {
    final provider = state.provider;
    if (provider == null) return;
    emit(_busy);
    _analytics.event('subscribe_start');
    final Checkout checkout;
    try {
      checkout = await _repo.checkoutSubscription(provider, tier: state.tier);
    } on SubscriptionError catch (e) {
      _analytics.event('subscribe_failed');
      if (!isClosed) emit(_idle(refusal: e.response));
      return;
    }
    var opened = false;
    try {
      opened = await _openUrl(Uri.parse(checkout.url!));
    } catch (_) {
      opened = false;
    }
    if (isClosed) return;
    if (!opened) {
      _analytics.event('subscribe_failed');
      emit(_idle(error: SubscribeError.browser));
      return;
    }
    emit(SubscribeState(price: state.price, prices: state.prices, options: state.options, provider: state.provider, tier: state.tier, waiting: true));
    _startPolling();
  }

  void _startPolling() {
    _poll?.cancel();
    final deadline = DateTime.now().add(pollFor);
    _poll = Timer.periodic(pollEvery, (timer) async {
      if (isClosed) {
        timer.cancel();
        return;
      }
      final q = await _repo.quota();
      if (isClosed) {
        timer.cancel();
        return;
      }
      // the plan the buyer chose is the account's now (a Free account is already "active")
      if (q?.active == true && (state.tier == null || q!.tier == state.tier)) {
        timer.cancel();
        _analytics.event('subscribe_success');
        await onActive();
        return;
      }
      if (DateTime.now().isAfter(deadline)) {
        timer.cancel();
        emit(_idle(error: SubscribeError.notActive));
      }
    });
  }

  Future<void> restore() async {
    final store = _store;
    if (store == null) return;
    emit(_busy);
    _analytics.event('subscribe_restore');
    // a purchase found goes on through _purchased, which ends the wait; nothing found would leave the buttons off
    SubscribeError error;
    try {
      if (await store.restore()) return;
      error = SubscribeError.noPurchase;
    } catch (_) {
      error = SubscribeError.play;
    }
    if (!isClosed) emit(_idle(error: error));
  }

  /// No provider usable right now: ask the account again (it may have been bought on another device).
  Future<void> check() async {
    emit(_busy);
    final q = await _repo.quota();
    if (q?.active == true && (state.tier == null || q!.tier == state.tier)) return onActive();
    if (!isClosed) {
      emit(_idle(error: q == null ? SubscribeError.noConnection : SubscribeError.noneActive));
    }
  }

  Future<void> _purchased(StorePurchase p) async {
    emit(_busy);
    try {
      final q = await _repo.verify(p.token, p.product);
      // a Free account is always active: a purchase only counts when it opened a paid plan
      if (!q.active || q.tier == 'free') {
        _analytics.event('subscribe_failed');
        if (!isClosed) emit(_idle(error: SubscribeError.notActive));
        return;
      }
      await p.complete();
      _analytics.event('subscribe_success');
      await onActive();
    } on SubscriptionError catch (e) {
      _analytics.event('subscribe_failed');
      if (!isClosed) emit(_idle(refusal: e.response));
    }
  }

  @override
  Future<void> close() async {
    _poll?.cancel();
    await _sub?.cancel();
    await _notBought?.cancel();
    return super.close();
  }
}
