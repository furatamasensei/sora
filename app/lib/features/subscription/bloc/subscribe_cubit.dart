import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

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
  SubscribeCubit(this._repo, this._store, {required this.onActive}) : super(const SubscribeState()) {
    _sub = _store?.purchases.listen(_purchased);
  }

  final SubscriptionRepository _repo;
  final SubscriptionStore? _store;

  /// The account is open now: the app moves on.
  final Future<void> Function() onActive;
  StreamSubscription<StorePurchase>? _sub;

  bool get canBuy => _store != null;

  Future<void> load() async {
    final price = await _store?.price();
    if (!isClosed) emit(state.copyWith(price: price));
  }

  Future<void> buy() async {
    final id = await _repo.accountId();
    final store = _store;
    if (id == null || store == null) return;
    emit(state.copyWith(busy: true, error: ''));
    if (!await store.buy(id) && !isClosed) {
      emit(state.copyWith(busy: false, error: 'Google Play belum bisa dibuka. Coba lagi.'));
    }
  }

  Future<void> restore() async {
    emit(state.copyWith(busy: true, error: ''));
    await _store?.restore();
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
      await onActive();
    } on SubscriptionError catch (e) {
      if (!isClosed) emit(state.copyWith(busy: false, error: e.message));
    }
  }

  @override
  Future<void> close() async {
    await _sub?.cancel();
    return super.close();
  }
}
