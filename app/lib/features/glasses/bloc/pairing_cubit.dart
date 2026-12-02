import '../../../core/analytics.dart';
import '../../../core/network/api_client.dart';

import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../data/glasses_repository.dart';
import '../data/pair_feed.dart';

class PairingState extends Equatable {
  const PairingState({this.payload, this.busy = false, this.failure, this.expired = false, this.paired = false});

  /// What the QR shows; null before a code is made (or after it ran out).
  final String? payload;
  final bool busy;

  /// The server refused; shown in the app's language.
  final ApiResponse? failure;

  /// The code ran out before the glasses scanned it: make a new one.
  final bool expired;

  /// The server lists glasses paired after the code was made: the page closes.
  final bool paired;

  @override
  List<Object?> get props => [payload, busy, failure, expired, paired];
}

/// WiFi name and password → a one-time code → the QR; then polls the account until new glasses show up.
class PairingCubit extends Cubit<PairingState> {
  PairingCubit(this._repo, {this.pollEvery = const Duration(seconds: 2), this._analytics = const NoAnalytics()})
    : super(const PairingState());
  final Analytics _analytics;
  final GlassesRepository _repo;
  final Duration pollEvery;

  /// paired_at per glasses id when the code was made: a new id or a newer pairing is ours.
  Map<String, int> _before = {};
  Timer? _poll, _expiry;

  Future<void> makeCode(String ssid, String password) async {
    emit(const PairingState(busy: true));
    try {
      final code = await _repo.pairCode();
      // the glasses can't pair before the QR shows, so this snapshot is from before any claim
      _before = {for (final d in await _repo.devices()) d.id: d.pairedAt};
      if (isClosed) return;
      emit(PairingState(payload: pairingPayload(ssid.trim(), password, code.code)));
      _poll = Timer.periodic(pollEvery, (_) => _check());
      _expiry = Timer(code.expiresIn, () {
        _poll?.cancel();
        if (!isClosed) emit(const PairingState(expired: true));
      });
    } on GlassesFailure catch (e) {
      if (!isClosed) emit(PairingState(failure: e.response));
    }
  }

  Future<void> _check() async {
    try {
      final now = await _repo.devices();
      if (isClosed || _poll?.isActive != true) return;
      if (now.any((d) => _before[d.id] != d.pairedAt)) {
        _stop();
        _analytics.event('glasses_paired');
        _analytics.user('glasses', 'yes');
        emit(PairingState(payload: state.payload, paired: true));
      }
    } on GlassesFailure {
      // a missed poll is retried on the next tick
    }
  }

  /// After a failed attempt: back to the form (fix the WiFi password, new code).
  void reset() {
    _stop();
    emit(const PairingState());
  }

  void _stop() {
    _poll?.cancel();
    _expiry?.cancel();
  }

  @override
  Future<void> close() {
    _stop();
    return super.close();
  }
}
