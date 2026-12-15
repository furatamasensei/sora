import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart' show GoogleSignInException, GoogleSignInExceptionCode;

import '../../../core/network/api_client.dart';
import '../data/auth_repository.dart';
import '../data/google_auth.dart';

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
  LoginCubit(this._auth, {this._askConsent}) : super(const LoginState());
  final AuthRepository _auth;

  /// Google's consent screen with Sora's permissions, shown as part of [signIn]; null where tools are not installed.
  final Future<void> Function()? _askConsent;

  bool get cancellable => _auth.signInCancellable;
  void cancel() => _auth.cancelSignIn();

  Future<void> signIn() => _sessionOf(() async {
    final token = await _auth.signInWithGoogle();
    try {
      await _askConsent?.call();
    } catch (e) {
      // the owner is signed in already: each tool asks again when it is installed
      debugPrint('izin Google gagal diminta: $e'); // l10n-ignore: log line, not shown
    }
    return token;
  });

  /// The account Google's own button signed in (a browser): the server trades it for a session the same way.
  Future<void> signedInWith(GoogleIdentity identity) {
    // a second press while the first account is traded is the same sign-in
    if (state.busy) return Future.value();
    return _sessionOf(() => _auth.signInWithGoogleIdentity(identity));
  }

  /// Google's own button refused. A closed picker is not an error; anything else is said on the page.
  void signInFailed([Object? error]) {
    if (error is GoogleSignInException) {
      debugPrint('masuk Google gagal: ${error.code.name} ${error.description ?? ''}'); // l10n-ignore: log line, not shown
      if (error.code == GoogleSignInExceptionCode.canceled || error.code == GoogleSignInExceptionCode.interrupted) {
        if (!isClosed) emit(const LoginState()); // the button comes back instead of "Signing in" forever
        return;
      }
    }
    if (!isClosed) emit(const LoginState(failed: true));
  }

  Future<void> _sessionOf(Future<String> Function() signIn) async {
    emit(const LoginState(busy: true));
    try {
      final token = await signIn();
      if (!isClosed) emit(LoginState(token: token));
    } on GoogleSignInException catch (e) {
      signInFailed(e);
    } on AuthFailure catch (e) {
      if (!isClosed) emit(LoginState(failed: true, failure: e.response));
    } catch (e) {
      if (!isClosed) emit(const LoginState(failed: true));
    }
  }
}
