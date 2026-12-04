import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/analytics.dart';
import '../../../core/network/api_client.dart';
import '../data/subscription_repository.dart';

/// One QRIS top-up: pick a pack, show its QR, wait for the server to see it paid.
class CreditsState extends Equatable {
  const CreditsState({this.options, this.selected, this.order, this.status, this.busy = false, this.refusal});

  /// Starts from the repository's last read so the page opens with its packs, no spinner.
  final PaymentOptions? options;

  /// The chosen pack's IDR price.
  final int? selected;
  final Checkout? order;
  final CreditStatus? status;
  final bool busy;

  /// The server's refusal, shown in the app's language.
  final ApiResponse? refusal;

  CreditsState copyWith({PaymentOptions? options, int? selected, Checkout? order, CreditStatus? status, bool? busy, ApiResponse? refusal}) => CreditsState(
    options: options ?? this.options,
    selected: selected ?? this.selected,
    order: order ?? this.order,
    status: status ?? this.status,
    busy: busy ?? this.busy,
    refusal: refusal ?? this.refusal,
  );

  @override
  List<Object?> get props => [options, selected, order, status, busy, refusal];
}

class CreditsCubit extends Cubit<CreditsState> {
  CreditsCubit(this._repo, {this._analytics = const NoAnalytics(), this.onPaid, this.pollEvery = const Duration(seconds: 3)})
    : super(CreditsState(options: _repo.lastPayments.value, selected: _repo.lastPayments.value?.packs.firstOrNull?.idr));

  final SubscriptionRepository _repo;
  final Analytics _analytics;

  /// Called once the server says the QR was paid (the profile refreshes its quota bar).
  final Future<void> Function()? onPaid;
  final Duration pollEvery;
  Timer? _poll;

  Future<void> load() async {
    final options = await _repo.payments() ?? state.options;
    if (isClosed) return;
    final packs = options?.packs ?? const <CreditPack>[];
    final selected = packs.any((p) => p.idr == state.selected) ? state.selected : packs.firstOrNull?.idr;
    emit(CreditsState(options: options, selected: selected));
  }

  void select(int idr) {
    if (state.busy || state.order != null) return;
    emit(state.copyWith(selected: idr));
  }

  Future<void> buy() async {
    final idr = state.selected;
    if (idr == null) return;
    _analytics.event('credits_start');
    emit(state.copyWith(busy: true));
    final Checkout order;
    try {
      order = await _repo.buyCredits(idr);
    } on SubscriptionError catch (e) {
      _analytics.event('credits_failed');
      if (!isClosed) emit(CreditsState(options: state.options, selected: idr, refusal: e.response));
      return;
    }
    if (isClosed) return;
    emit(
      CreditsState(
        options: state.options,
        selected: idr,
        order: order,
        status: const CreditStatus(status: 'menunggu'),
      ),
    );
    _startPolling();
  }

  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(pollEvery, (timer) async {
      final order = state.order;
      if (order?.id == null) {
        timer.cancel();
        return;
      }
      if (order!.expires != null && DateTime.now().isAfter(order.expires!)) {
        timer.cancel();
        emit(
          state.copyWith(
            status: CreditStatus(status: 'kedaluwarsa', qr: state.order?.qr),
          ),
        );
        return;
      }
      final status = await _repo.credit(order.id!);
      if (isClosed) {
        timer.cancel();
        return;
      }
      if (status == null) return; // offline: keep the QR and ask again
      emit(state.copyWith(status: status, busy: false));
      if (!status.paid && !status.expired && order.expires != null && DateTime.now().isAfter(order.expires!)) {
        timer.cancel();
        emit(
          state.copyWith(
            status: CreditStatus(status: 'kedaluwarsa', qr: status.qr),
          ),
        );
        return;
      }
      if (status.paid) {
        timer.cancel();
        _analytics.event('credits_paid');
        await onPaid?.call();
      } else if (status.expired) {
        timer.cancel();
      }
    });
  }

  /// "Another pack": forgets the finished order but keeps the packs.
  void reset() {
    _poll?.cancel();
    emit(CreditsState(options: state.options, selected: state.selected));
  }

  @override
  Future<void> close() async {
    _poll?.cancel();
    return super.close();
  }
}
