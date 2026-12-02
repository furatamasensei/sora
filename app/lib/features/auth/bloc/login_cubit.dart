import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart' show GoogleSignInException, GoogleSignInExceptionCode;

import '../../../core/network/api_client.dart';
import '../data/auth_repository.dart';

class LoginState extends Equatable {
  const LoginState({this.busy = false, this.failed = false, this.failure, this.token});
  final bool busy;

  /// Google's refusal or any other failure; the page words it in the app's language.
  final bool failed;

  /// The server's refusal, when it was the server that said no.
  final ApiResponse? failure;

  /// Set once signed in: the app takes it from here.
  final String? token;

  @override
  List<Object?> get props => [busy, failed, failure, token];
}

class LoginCubit extends Cubit<LoginState> {
  LoginCubit(this._auth) : super(const LoginState());
  final AuthRepository _auth;

  bool get cancellable => _auth.signInCancellable;
  void cancel() => _auth.cancelSignIn();

  Future<void> signIn() async {
    emit(const LoginState(busy: true));
    try {
      final token = await _auth.signInWithGoogle();
      if (!isClosed) emit(LoginState(token: token));
    } on GoogleSignInException catch (e) {
      debugPrint('masuk Google gagal: ${e.code.name} ${e.description ?? ''}'); // l10n-ignore: log line, not shown
      // closing Google's picker is not an error
      final quiet = e.code == GoogleSignInExceptionCode.canceled || e.code == GoogleSignInExceptionCode.interrupted;
      if (!isClosed) emit(LoginState(failed: !quiet));
    } on AuthFailure catch (e) {
      if (!isClosed) emit(LoginState(failed: true, failure: e.response));
    } catch (e) {
      if (!isClosed) emit(const LoginState(failed: true));
    }
  }
}
