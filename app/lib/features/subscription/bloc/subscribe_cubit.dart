import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/analytics.dart';
import '../../../core/network/api_client.dart';
import '../data/play_store.dart';
import '../data/subscription_repository.dart';

/// What went wrong here, worded by the page; a server refusal keeps its response instead ([refusal]).
enum SubscribeError { play, notActive, noneActive, noConnection, noPurchase, purchaseFailed }

class SubscribeState extends Equatable {
  const SubscribeState({this.price, this.busy = false, this.error, this.refusal});

  /// Play's price in the buyer's currency; null until loaded (or on a computer).
  final String? price;
  final bool busy;
  final SubscribeError? error;

  /// The server's refusal of a purchase.
  final ApiResponse? refusal;

  SubscribeState copyWith({String? price, bool? busy, SubscribeError? error, ApiResponse? refusal}) => SubscribeState(
    price: price ?? this.price,
    busy: busy ?? this.busy,
    error: error ?? this.error,
    refusal: refusal ?? this.refusal,
  );

  @override
  List<Object?> get props => [price, busy, error, refusal];
}

/// The subscribe screen: buy or restore on Android (`store`), or check again on a computer (no store).
class SubscribeCubit extends Cubit<SubscribeState> {
  SubscribeCubit(this._repo, this._store, {required this.onActive, this._analytics = const NoAnalytics()})
    : super(const SubscribeState()) {
    _sub = _store?.purchases.listen(_purchased);
    _notBought = _store?.notBought.listen((cancelled) {
      if (!isClosed) emit(SubscribeState(price: state.price, error: cancelled ? null : SubscribeError.purchaseFailed));
    });
  }

  final SubscriptionRepository _repo;
  final SubscriptionStore? _store;
  final Analytics _analytics;

  /// The account is open now: the app moves on.
  final Future<void> Function() onActive;
  StreamSubscription<StorePurchase>? _sub;
  StreamSubscription<bool>? _notBought;

  bool get canBuy => _store != null;

  Future<void> load() async {
    _analytics.event('subscribe_view');
    final price = await _store?.price();
    if (!isClosed) emit(state.copyWith(price: price));
  }

  Future<void> buy() async {
    final id = await _repo.accountId();
    final store = _store;
    if (id == null || store == null) return;
    emit(SubscribeState(price: state.price, busy: true));
    _analytics.event('subscribe_start');
    if (!await store.buy(id) && !isClosed) {
      emit(SubscribeState(price: state.price, error: SubscribeError.play));
    }
  }

  Future<void> restore() async {
    final store = _store;
    if (store == null) return;
    emit(SubscribeState(price: state.price, busy: true));
    _analytics.event('subscribe_restore');
    // a purchase found goes on through _purchased, which ends the wait; nothing found would leave the buttons off
    SubscribeError error;
    try {
      if (await store.restore()) return;
      error = SubscribeError.noPurchase;
    } catch (_) {
      error = SubscribeError.play;
    }
    if (!isClosed) emit(SubscribeState(price: state.price, error: error));
  }

  /// A computer: the subscription was bought on the phone.
  Future<void> check() async {
    emit(SubscribeState(price: state.price, busy: true));
    final q = await _repo.quota();
    if (q?.active == true) return onActive();
    if (!isClosed) {
      emit(
        SubscribeState(price: state.price, error: q == null ? SubscribeError.noConnection : SubscribeError.noneActive),
      );
    }
  }

  Future<void> _purchased(StorePurchase p) async {
    emit(SubscribeState(price: state.price, busy: true));
    try {
      final q = await _repo.verify(p.token, p.product);
      if (!q.active) {
        _analytics.event('subscribe_failed');
        if (!isClosed) emit(SubscribeState(price: state.price, error: SubscribeError.notActive));
        return;
      }
      await p.complete();
      _analytics.event('subscribe_success');
      await onActive();
    } on SubscriptionError catch (e) {
      _analytics.event('subscribe_failed');
      if (!isClosed) emit(SubscribeState(price: state.price, refusal: e.response));
    }
  }

  @override
  Future<void> close() async {
    await _sub?.cancel();
    await _notBought?.cancel();
    return super.close();
  }
}
