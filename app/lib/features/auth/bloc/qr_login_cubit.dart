import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../data/auth_repository.dart';

class QrLoginState extends Equatable {
  const QrLoginState({this.code, this.error = '', this.token});

  /// What the QR shows (after [loginQrPrefix]); null while it is being made.
  final String? code;
  final String error;

  /// The phone approved: the computer is signed in.
  final String? token;

  @override
  List<Object?> get props => [code, error, token];
}

/// The computer's side: a one-time code as a QR, polled until the signed-in phone approves it (renewed when it runs
/// out).
class QrLoginCubit extends Cubit<QrLoginState> {
  QrLoginCubit(this._auth, {this.pollEvery = const Duration(seconds: 2)}) : super(const QrLoginState());
  final AuthRepository _auth;
  final Duration pollEvery;
  String? _secret;
  Timer? _timer;
  bool _polling = false;

  Future<void> start() async {
    await _newCode();
    _timer = Timer.periodic(pollEvery, (_) => _poll());
  }

  Future<void> _newCode() async {
    try {
      final (code, secret) = await _auth.newLoginCode();
      _secret = secret;
      if (!isClosed) emit(QrLoginState(code: code));
    } catch (e) {
      if (!isClosed) emit(QrLoginState(error: 'Gagal membuat kode: $e'));
    }
  }

  Future<void> _poll() async {
    if (_polling || state.token != null) return; // a slow server must not stack polls
    _polling = true;
    try {
      final code = state.code;
      if (code == null) return await _newCode(); // the first one failed: keep trying
      final token = await _auth.pollLoginCode(code, _secret!);
      if (token != null && !isClosed) {
        _timer?.cancel();
        emit(QrLoginState(code: code, token: token));
      }
    } on LoginCodeExpired {
      await _newCode();
    } catch (e) {
      if (!isClosed) emit(QrLoginState(code: state.code, error: 'Tidak tersambung ke server: $e'));
    } finally {
      _polling = false;
    }
  }

  @override
  Future<void> close() {
    _timer?.cancel();
    return super.close();
  }
}
