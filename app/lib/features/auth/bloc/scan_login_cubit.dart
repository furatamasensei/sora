import 'package:flutter_bloc/flutter_bloc.dart';

import '../data/auth_repository.dart';

/// Which scanned code the phone tries next: one at a time, and never again one that failed (its QR stays in front of
/// the camera, so it would be retried every frame).
class ScanGate {
  final _failed = <String>{};
  bool _busy = false, _done = false;

  /// The code to approve now from the scanned values, or null (busy, done, failed before, or no login QR).
  String? take(Iterable<String> scanned) {
    if (_busy || _done) return null;
    final code = scanned.map(loginCodeFrom).nonNulls.where((c) => !_failed.contains(c)).firstOrNull;
    if (code != null) _busy = true;
    return code;
  }

  void failed(String code) {
    _failed.add(code);
    _busy = false;
  }

  void done() => _done = true;
}

enum ScanStep { looking, linking, linked, failed }

/// The phone's side: approves a scanned computer QR, so that computer signs in to this account.
class ScanLoginCubit extends Cubit<(ScanStep, String)> {
  ScanLoginCubit(this._auth) : super((ScanStep.looking, 'Arahkan kamera ke QR di komputer'));
  final AuthRepository _auth;
  final _gate = ScanGate();

  /// Values the camera read; any other QR (WiFi, links) is ignored.
  Future<void> scanned(Iterable<String> values) async {
    final code = _gate.take(values);
    if (code == null) return;
    emit((ScanStep.linking, 'Menautkan…'));
    try {
      await _auth.approveLoginCode(code);
      _gate.done();
      if (!isClosed) emit((ScanStep.linked, 'Komputer sudah masuk'));
    } catch (e) {
      _gate.failed(code);
      if (!isClosed) emit((ScanStep.failed, 'Gagal: $e. Pindai kode baru di komputer.'));
    }
  }
}
