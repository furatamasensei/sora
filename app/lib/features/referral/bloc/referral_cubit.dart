import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/load_status.dart';
import '../../../core/network/api_client.dart';
import '../data/referral_repository.dart';

class ReferralState extends Equatable {
  const ReferralState({this.info, this.status = LoadStatus.loading, this.busy = false, this.refusal, this.saved = false});

  final ReferralInfo? info;
  final LoadStatus status;

  /// A code is being sent; the button waits for the answer.
  final bool busy;

  /// The server refused the entered code; the page says it in the user's language.
  final ApiResponse? refusal;

  /// A code was just accepted (the page says so once).
  final bool saved;

  ReferralState copyWith({ReferralInfo? info, LoadStatus? status, bool? busy, ApiResponse? refusal, bool clearRefusal = false, bool? saved}) =>
      ReferralState(
        info: info ?? this.info,
        status: status ?? this.status,
        busy: busy ?? this.busy,
        refusal: clearRefusal ? null : refusal ?? this.refusal,
        saved: saved ?? this.saved,
      );

  @override
  List<Object?> get props => [info, status, busy, refusal, saved];
}

/// The referral page: the code to share, the counts, and entering a friend's code once.
class ReferralCubit extends Cubit<ReferralState> {
  ReferralCubit(this._repo)
    : super(
        ReferralState(
          info: _repo.snapshot,
          status: _repo.snapshot == null ? LoadStatus.loading : LoadStatus.ready,
        ),
      );
  final ReferralRepository _repo;

  Future<void> load() async {
    final info = await _repo.fetch();
    if (isClosed) return;
    emit(state.copyWith(info: info, status: info != null ? LoadStatus.ready : LoadStatus.failed));
  }

  Future<void> redeem(String code) async {
    if (code.trim().isEmpty || state.busy) return;
    emit(state.copyWith(busy: true, clearRefusal: true, saved: false));
    try {
      final info = await _repo.redeem(code);
      if (!isClosed) emit(state.copyWith(info: info, busy: false, saved: true));
    } on ReferralError catch (error) {
      if (!isClosed) emit(state.copyWith(busy: false, refusal: error.response));
    }
  }
}
