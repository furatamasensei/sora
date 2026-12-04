import 'package:equatable/equatable.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/load_status.dart';
import '../../../core/network/api_client.dart';
import '../../../l10n/app_localizations.dart';
import '../data/byok_models.dart';
import '../data/byok_repository.dart';

class ByokState extends Equatable {
  const ByokState({this.snapshot, this.status = LoadStatus.loading, this.busy = false, this.message, this.messageId = 0});
  final ByokSnapshot? snapshot;
  final LoadStatus status;

  /// A key is being checked, saved or deleted.
  final bool busy;

  /// The last refusal in the user's language; a new one bumps [messageId] so the page says it again.
  final String? message;
  final int messageId;

  ByokState copyWith({ByokSnapshot? snapshot, LoadStatus? status, bool? busy, String? message}) => ByokState(
    snapshot: snapshot ?? this.snapshot,
    status: status ?? this.status,
    busy: busy ?? this.busy,
    message: message,
    messageId: message == null ? messageId : messageId + 1,
  );

  @override
  List<Object?> get props => [snapshot, status, busy, message, messageId];
}

/// The owner's keys and routes: the page draws the prefetched snapshot at once, then the fresh one; every write
/// keeps the server's answer, which is the new snapshot.
class ByokCubit extends Cubit<ByokState> {
  ByokCubit(this._repo, {AppLocalizations? l10n})
    : _l10n = l10n ?? lookupAppLocalizations(const Locale('id')),
      super(ByokState(
        snapshot: _repo.snapshot,
        status: _repo.snapshot == null ? LoadStatus.loading : LoadStatus.ready,
      ));
  final ByokRepository _repo;

  /// The user's texts for the refusals; Indonesian when not given (tests).
  final AppLocalizations _l10n;

  Future<void> load() async {
    final fresh = await _repo.fetch();
    if (isClosed) return;
    emit(state.copyWith(
      snapshot: _repo.snapshot,
      status: fresh || _repo.snapshot != null ? LoadStatus.ready : LoadStatus.failed,
    ));
  }

  Future<bool> add(String provider, String key) => _apply(() => _repo.add(provider, key));

  Future<bool> remove(String provider) => _apply(() => _repo.remove(provider));

  Future<bool> setRoute(String capability, String? provider, {String model = ''}) =>
      _apply(() => _repo.setRoute(capability, provider, model: model));

  Future<List<String>?> models(String provider) => _repo.models(provider);

  Future<bool> _apply(Future<ApiResponse> Function() call) async {
    emit(state.copyWith(busy: true));
    final r = await call();
    if (isClosed) return r.ok;
    emit(state.copyWith(
      snapshot: _repo.snapshot,
      status: LoadStatus.ready,
      busy: false,
      message: r.ok ? null : _refusal(r),
    ));
    return r.ok;
  }

  /// The server's code in the page's words; anything else falls back to the shared mapping.
  String _refusal(ApiResponse r) {
    final code = r.data is Map ? (r.data! as Map)['code'] : null;
    return switch (code) {
      'invalid_api_key' => _l10n.byokKeyInvalid,
      'unknown_provider' => _l10n.byokProviderUnknown,
      'invalid_capability' => _l10n.byokCapabilityUnsupported,
      'no_key' => _l10n.byokKeyNeeded,
      'provider_unreachable' => _l10n.byokProviderUnreachable,
      _ => r.status == 0 ? _l10n.errorOffline : _l10n.errorServer,
    };
  }
}
