import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart' show GoogleSignInException, GoogleSignInExceptionCode;

import '../data/auth_repository.dart';

class LoginState extends Equatable {
  const LoginState({this.busy = false, this.failed = false, this.token});
  final bool busy;

  /// Google's refusal or any other failure; the page words it in the app's language.
  final bool failed;

  /// Set once signed in: the app takes it from here.
  final String? token;

  @override
  List<Object?> get props => [busy, failed, token];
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
      debugPrint('masuk Google gagal: ${e.code.name} ${e.description ?? ''}'); // in the log even when not shown
      // closing Google's picker is not an error
      final quiet = e.code == GoogleSignInExceptionCode.canceled || e.code == GoogleSignInExceptionCode.interrupted;
      if (!isClosed) emit(LoginState(failed: !quiet));
    } catch (e) {
      if (!isClosed) emit(const LoginState(failed: true));
    }
  }
}
