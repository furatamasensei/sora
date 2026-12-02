import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/analytics.dart';
import '../data/play_store.dart';
import '../data/subscription_repository.dart';

class SubscribeState extends Equatable {
  const SubscribeState({this.price, this.busy = false, this.error = ''});

  /// Play's price in the buyer's currency; null until loaded (or on a computer).
  final String? price;
  final bool busy;
  final String error;

  SubscribeState copyWith({String? price, bool? busy, String? error}) =>
      SubscribeState(price: price ?? this.price, busy: busy ?? this.busy, error: error ?? this.error);

  @override
  List<Object?> get props => [price, busy, error];
}

/// The subscribe screen: buy or restore on Android (`store`), or check again on a computer (no store).
class SubscribeCubit extends Cubit<SubscribeState> {
  SubscribeCubit(this._repo, this._store, {required this.onActive, this._analytics = const NoAnalytics()})
    : super(const SubscribeState()) {
    _sub = _store?.purchases.listen(_purchased);
    _notBought = _store?.notBought.listen((cancelled) {
      if (!isClosed) emit(state.copyWith(busy: false, error: cancelled ? '' : 'Pembelian belum berhasil. Coba lagi.'));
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
    emit(state.copyWith(busy: true, error: ''));
    _analytics.event('subscribe_start');
    if (!await store.buy(id) && !isClosed) {
      emit(state.copyWith(busy: false, error: 'Google Play belum bisa dibuka. Coba lagi.'));
    }
  }

  Future<void> restore() async {
    final store = _store;
    if (store == null) return;
    emit(state.copyWith(busy: true, error: ''));
    _analytics.event('subscribe_restore');
    // a purchase found goes on through _purchased, which ends the wait; nothing found would leave the buttons off
    String error;
    try {
      if (await store.restore()) return;
      error = 'Belum ada langganan di akun Google Play ini.';
    } catch (_) {
      error = 'Google Play belum bisa dibuka. Coba lagi.';
    }
    if (!isClosed) emit(state.copyWith(busy: false, error: error));
  }

  /// A computer: the subscription was bought on the phone.
  Future<void> check() async {
    emit(state.copyWith(busy: true, error: ''));
    final q = await _repo.quota();
    if (q?.active == true) return onActive();
    if (!isClosed) emit(state.copyWith(busy: false, error: q == null ? 'Tidak ada koneksi. Coba lagi.' : 'Belum ada langganan aktif di akun ini.'));
  }

  Future<void> _purchased(StorePurchase p) async {
    emit(state.copyWith(busy: true, error: ''));
    try {
      final q = await _repo.verify(p.token, p.product);
      if (!q.active) throw const SubscriptionError('Langganan belum aktif. Coba lagi sebentar lagi.');
      await p.complete();
      _analytics.event('subscribe_success');
      await onActive();
    } on SubscriptionError catch (e) {
      _analytics.event('subscribe_failed');
      if (!isClosed) emit(state.copyWith(busy: false, error: e.message));
    }
  }

  @override
  Future<void> close() async {
    await _sub?.cancel();
    await _notBought?.cancel();
    return super.close();
  }
}
