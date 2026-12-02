import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/network/api_client.dart';
import '../data/glasses_repository.dart';

class GlassesState extends Equatable {
  const GlassesState({this.devices, this.failure});

  /// Null while loading.
  final List<PairedGlasses>? devices;

  /// The server's refusal, shown in the app's language.
  final ApiResponse? failure;

  @override
  List<Object?> get props => [devices, failure];
}

/// The account's glasses: listing and unpairing.
class GlassesCubit extends Cubit<GlassesState> {
  GlassesCubit(this._repo) : super(const GlassesState());
  final GlassesRepository _repo;

  Future<void> load() async {
    try {
      final d = await _repo.devices();
      if (!isClosed) emit(GlassesState(devices: d));
    } on GlassesFailure catch (e) {
      if (!isClosed) emit(GlassesState(devices: state.devices, failure: e.response));
    }
  }

  Future<void> unpair(String id) async {
    try {
      await _repo.unpair(id);
      await load();
    } on GlassesFailure catch (e) {
      if (!isClosed) emit(GlassesState(devices: state.devices, failure: e.response));
    }
  }
}
